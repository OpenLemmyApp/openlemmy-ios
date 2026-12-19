import Foundation
import CPT
import CTor

/// Runs the Tor client inside the app and talks to it over its control connection.
///
/// Tor is built from source by `scripts/tor/build-tor.sh` (see docs/TOR.md). It can only be
/// started once per process (tor_api.h), so it is never stopped: "off" means
/// `DisableNetwork 1`, which closes its connections and keeps it idle.
public final class TorService: @unchecked Sendable {
    public static let shared = TorService()

    public struct Bootstrap: Sendable, Equatable {
        /// 0...100. Tor is usable at 100.
        public var progress: Int
        /// Tor's own short description, such as "Loading relay descriptors".
        public var summary: String
        /// Set when Tor reports a problem while connecting (for example no network).
        public var warning: String?
    }

    public enum TorError: LocalizedError, Equatable {
        case notStarted
        case exited
        case control(String)
        case timedOut

        public var errorDescription: String? {
            switch self {
            case .notStarted: String(localized: "Tor is not running.")
            case .exited: String(localized: "Tor stopped unexpectedly. Restart the app to try again.")
            case let .control(message): String(localized: "Tor answered: \(message)")
            case .timedOut: String(localized: "Tor could not connect in time.")
            }
        }
    }

    private let lock = NSLock()
    private var control: ControlConnection?
    private var exited = false
    private var dataDirectory: URL?

    init() {}

    /// The version of the Tor code inside the app, e.g. "tor 0.4.9.18".
    public var version: String { String(cString: tor_api_get_provider_version()) }

    public var isStarted: Bool { lock.withLock { control != nil } }

    /// The version of the bridge transports inside the app, e.g. "lyrebird 0.10.1".
    public var transportsVersion: String { String(cString: OpenLemmyPTVersion()) }

    /// Starts Tor on a thread of its own, with the network on. Does nothing if it already runs.
    /// With bridge lines, Tor reaches the Tor network only through them from the start.
    public func start(dataDirectory: URL, bridges: [String] = []) throws {
        try lock.withLock {
            guard control == nil else { return }
            if exited { throw TorError.exited }
            try FileManager.default.createDirectory(
                at: dataDirectory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            // Tor refuses a data directory others can read.
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dataDirectory.path)
            self.dataDirectory = dataDirectory
            let bridgeOptions = try Self.bridgeOptions(bridges, dataDirectory: dataDirectory)

            var arguments = [
                "tor",
                "--ignore-missing-torrc",
                "--DataDirectory", dataDirectory.path,
                // A port picked by the system, on the loopback address only. Every new
                // destination host gets its own circuit, so an image host and the instance
                // don't see the same exit.
                "--SocksPort", "127.0.0.1:auto IsolateDestAddr",
                // Refuse SOCKS requests that carry an IP address instead of a host name: if
                // the phone ever resolved a name itself (a DNS leak), the request fails.
                "--SafeSocks", "1",
                "--ClientOnly", "1",
                "--AvoidDiskWrites", "1",
                "--DisableNetwork", "0",
            ]
            for (key, value) in bridgeOptions { arguments += ["--\(key)", value] }
            #if DEBUG
            arguments += ["--Log", "notice stderr"]
            #else
            arguments += ["--Log", "err stderr"]
            #endif

            guard let config = tor_main_configuration_new() else { throw TorError.notStarted }
            // tor_api.h: argv must stay valid while Tor runs, which is the life of the app.
            let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: arguments.count + 1)
            for (index, argument) in arguments.enumerated() { argv[index] = strdup(argument) }
            argv[arguments.count] = nil
            guard tor_main_configuration_set_command_line(config, Int32(arguments.count), argv) == 0 else {
                throw TorError.notStarted
            }
            // An "owning" control connection, already authenticated. Tor quits if it closes.
            let socket = tor_main_configuration_setup_control_socket(config)
            guard socket != INVALID_TOR_CONTROL_SOCKET else { throw TorError.notStarted }

            nonisolated(unsafe) let runConfig = config
            let thread = Thread { [weak self] in
                _ = tor_run_main(runConfig)
                self?.lock.withLock { self?.exited = true }
            }
            thread.name = "Tor"
            thread.stackSize = 4 << 20
            thread.start()
            control = ControlConnection(socket: socket)
        }
    }

    /// Switches bridges while Tor runs. Turn the network off first and on again afterwards,
    /// so that no connection made without them stays open.
    public func setBridges(_ lines: [String]) throws {
        let directory: URL = try lock.withLock {
            guard let dataDirectory else { throw TorError.notStarted }
            return dataDirectory
        }
        let options = try Self.bridgeOptions(lines, dataDirectory: directory)
        if options.isEmpty {
            // A key without a value goes back to its default (no bridges, no transports).
            _ = try send("SETCONF UseBridges=0 Bridge ClientTransportPlugin")
        } else {
            let settings = options.map { "\($0.key)=\(TorBridges.quoted($0.value))" }.joined(separator: " ")
            _ = try send("SETCONF \(settings)")
        }
    }

    /// The relays (or bridges) Tor's built circuits start at right now: their fingerprints.
    public func firstHops() throws -> Set<String> {
        let lines = try send("GETINFO circuit-status")
        // circuit-status=\n12 BUILT $FINGERPRINT~nick,$FP~nick,... PURPOSE=...\n...
        var hops = Set<String>()
        for line in lines.joined(separator: "\n").split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ")
            guard words.count >= 3, words[1] == "BUILT", words[2].hasPrefix("$") else { continue }
            let first = words[2].dropFirst().prefix(40)
            if first.count == 40 { hops.insert(first.uppercased()) }
        }
        return hops
    }

    /// Tor options for these bridge lines: UseBridges, one ClientTransportPlugin per
    /// transport (pointing at the transports running inside the app) and the Bridge lines.
    static func bridgeOptions(_ lines: [String], dataDirectory: URL) throws -> [(key: String, value: String)] {
        guard !lines.isEmpty else { return [] }
        var options: [(key: String, value: String)] = [("UseBridges", "1")]
        for transport in TorBridges.transports(in: lines) {
            let port = try transportPort(transport, dataDirectory: dataDirectory)
            options.append(("ClientTransportPlugin", "\(transport) socks5 127.0.0.1:\(port)"))
        }
        for line in lines {
            guard TorBridges.normalized(line) == line else { throw TorError.control("not a usable bridge line") }
            options.append(("Bridge", line))
        }
        return options
    }

    /// The local SOCKS port of one of lyrebird's transports, which run inside the app.
    /// The first call starts them; obfs4 keeps its state in `pt_state` next to Tor's.
    static func transportPort(_ name: String, dataDirectory: URL) throws -> Int {
        let state = dataDirectory.appending(path: "pt_state", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let started = state.path.withCString { OpenLemmyPTStart(UnsafeMutablePointer(mutating: $0)) }
        guard started == 0 else { throw TorError.control("the bridge transports did not start") }
        let port = name.withCString { Int(OpenLemmyPTPort(UnsafeMutablePointer(mutating: $0))) }
        guard port > 0 else { throw TorError.control("no \(name) transport") }
        return port
    }

    /// Turns Tor's network use on or off. Off closes its connections.
    public func setNetworkEnabled(_ enabled: Bool) throws {
        _ = try send("SETCONF DisableNetwork=\(enabled ? 0 : 1)")
    }

    /// Asks for fresh circuits, so later requests come from a different exit.
    public func newIdentity() throws {
        _ = try send("SIGNAL NEWNYM")
    }

    public func bootstrap() throws -> Bootstrap {
        let lines = try send("GETINFO status/bootstrap-phase")
        let value = lines.first { $0.hasPrefix("status/bootstrap-phase=") } ?? ""
        let fields = Self.keywords(value)
        return Bootstrap(
            progress: Int(fields["PROGRESS"] ?? "") ?? 0,
            summary: fields["SUMMARY"] ?? "",
            warning: value.contains(" WARN ") ? (fields["WARNING"] ?? fields["SUMMARY"]) : nil
        )
    }

    /// Whether Tor has a working circuit right now.
    public func hasCircuit() throws -> Bool {
        try send("GETINFO status/circuit-established").contains("status/circuit-established=1")
    }

    /// The local SOCKS port Tor listens on.
    public func socksPort() throws -> Int {
        let lines = try send("GETINFO net/listeners/socks")
        // net/listeners/socks="127.0.0.1:53211"
        guard let line = lines.first(where: { $0.hasPrefix("net/listeners/socks=") }),
              let colon = line.lastIndex(of: ":"),
              let port = Int(line[line.index(after: colon)...].filter(\.isNumber)),
              line.contains("127.0.0.1:") else {
            throw TorError.control("no SOCKS listener")
        }
        return port
    }

    /// Waits until Tor has a circuit and returns its SOCKS port.
    public func waitUntilReady(
        timeout: Duration = .seconds(120),
        progress: @Sendable (Bootstrap) -> Void = { _ in }
    ) async throws -> Int {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            try Task.checkCancellation()
            let state = try bootstrap()
            progress(state)
            // After DisableNetwork goes back to 0 the bootstrap phase can still read 100 from
            // before, so also ask whether a circuit exists now.
            if state.progress >= 100, try hasCircuit() { return try socksPort() }
            try await Task.sleep(for: .milliseconds(400))
        }
        throw TorError.timedOut
    }

    private func send(_ command: String) throws -> [String] {
        let connection: ControlConnection = try lock.withLock {
            if exited { throw TorError.exited }
            guard let control else { throw TorError.notStarted }
            return control
        }
        return try connection.send(command)
    }

    /// `KEY=value KEY="quoted value"` → dictionary.
    static func keywords(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(text)
        while let equals = rest.firstIndex(of: "=") {
            let key = rest[..<equals].split(separator: " ").last.map(String.init) ?? ""
            rest = rest[rest.index(after: equals)...]
            let value: Substring
            if rest.first == "\"" {
                rest = rest.dropFirst()
                let end = rest.firstIndex(of: "\"") ?? rest.endIndex
                value = rest[..<end]
                rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
            } else {
                let end = rest.firstIndex(of: " ") ?? rest.endIndex
                value = rest[..<end]
                rest = rest[end...]
            }
            if !key.isEmpty { result[key] = String(value) }
        }
        return result
    }
}

/// Tor's control protocol over the owning socket: one command at a time, text lines.
final class ControlConnection: @unchecked Sendable {
    private let socket: Int32
    private let lock = NSLock()
    private var buffer = Data()

    init(socket: Int32) {
        self.socket = socket
    }

    /// Sends one command and returns the reply lines without their status codes. Throws
    /// unless the reply is 250.
    func send(_ command: String) throws -> [String] {
        try lock.withLock {
            precondition(!command.contains("\r") && !command.contains("\n"))
            try write(Data((command + "\r\n").utf8))
            var lines: [String] = []
            while true {
                let line = try readLine()
                guard line.count >= 4 else { throw TorService.TorError.control(line) }
                let code = line.prefix(3)
                let separator = line[line.index(line.startIndex, offsetBy: 3)]
                let text = String(line.dropFirst(4))
                if code == "650" { continue } // an event; none are asked for
                guard code == "250" else { throw TorService.TorError.control(text) }
                switch separator {
                case " ":
                    return lines
                case "+":
                    // Data reply: lines until a single ".".
                    var data = [text]
                    while true {
                        let next = try readLine()
                        if next == "." { break }
                        data.append(next.hasPrefix("..") ? String(next.dropFirst()) : next)
                    }
                    lines.append(data.joined(separator: "\n"))
                default:
                    lines.append(text)
                }
            }
        }
    }

    private func write(_ data: Data) throws {
        try data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.write(socket, raw.baseAddress! + offset, raw.count - offset)
                if sent < 0 {
                    if errno == EINTR { continue }
                    throw TorService.TorError.exited
                }
                offset += sent
            }
        }
    }

    private func readLine() throws -> String {
        while true {
            if let end = buffer.firstRange(of: Data("\r\n".utf8)) {
                let line = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex..<end.upperBound)
                return line
            }
            var chunk = [UInt8](repeating: 0, count: 4096)
            let count = Darwin.read(socket, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw TorService.TorError.exited }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }
}
