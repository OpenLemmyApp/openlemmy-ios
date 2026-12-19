import Foundation
import Testing
@testable import OpenLemmyTor
import OpenLemmyKit

@Suite("Tor bridges")
struct TorBridgesTests {
    static let obfs4 = "obfs4 192.0.2.10:443 0123456789ABCDEF0123456789ABCDEF01234567 cert=abcDEF+/123 iat-mode=0"

    @Test func readsPastedLines() {
        let parsed = TorBridges.parse("""
        Bridge \(Self.obfs4)

          \(Self.obfs4)
        snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://example.org/
        webtunnel [2001:db8::1]:443 0123456789ABCDEF0123456789ABCDEF01234567 url=https://example.org/x
        """)
        #expect(parsed.lines.count == 2)
        #expect(parsed.lines[0] == Self.obfs4)
        #expect(parsed.lines[1].hasPrefix("snowflake 192.0.2.3:80 "))
        #expect(parsed.rejected.count == 1)
    }

    @Test func refusesLinesThatCouldChangeTheCommand() {
        for line in [
            "obfs4 192.0.2.10:443 cert=abc\" UseBridges=0",
            "obfs4 192.0.2.10:443 cert=a\\b",
            "obfs4 192.0.2.10:443 cert=a\u{07}",
            "obfs4 192.0.2.10:443 0123456789ABCDEF0123456789ABCDEF01234567 iat-mode=0", // no cert
            "obfs4 example.org:443 cert=abc",                                       // a name, not an address
            "obfs4 192.0.2.10:70000 cert=abc",
            "obfs4 192.0.2.300:443 cert=abc",
            "obfs4 192.0.2.10:443 XYZ cert=abc",
            "meek_lite 192.0.2.18:80 url=https://example.org/",
            "192.0.2.10:443 0123456789ABCDEF0123456789ABCDEF01234567",
        ] {
            #expect(TorBridges.normalized(line) == nil, "\(line)")
        }
    }

    @Test func builtInBridgesAreUsable() {
        #expect(!BuiltInBridges.snowflake.isEmpty && !BuiltInBridges.obfs4.isEmpty)
        for line in BuiltInBridges.snowflake + BuiltInBridges.obfs4 {
            #expect(TorBridges.normalized(line) == line, "\(line)")
        }
        #expect(BridgeSettings(mode: .snowflake).lines == BuiltInBridges.snowflake)
        #expect(BridgeSettings(mode: .none).lines.isEmpty)
    }

    @Test func optionsPointTorAtTheTransportsInsideTheApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "openlemmy-pt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let options = try TorService.bridgeOptions([Self.obfs4] + BuiltInBridges.snowflake, dataDirectory: folder)
        #expect(options.first! == ("UseBridges", "1"))
        let plugins = options.filter { $0.key == "ClientTransportPlugin" }.map(\.value)
        #expect(plugins.count == 2)
        #expect(plugins.allSatisfy { $0.contains(" socks5 127.0.0.1:") })
        #expect(options.filter { $0.key == "Bridge" }.count == 1 + BuiltInBridges.snowflake.count)
        #expect(try TorService.bridgeOptions([], dataDirectory: folder).isEmpty)
        // The transports answer on loopback only.
        let port = try TorService.transportPort("obfs4", dataDirectory: folder)
        #expect(port > 0)
        #expect(TorService.shared.transportsVersion == "lyrebird 0.10.1")
    }

    @Test func quotesForTheControlProtocol() {
        #expect(TorBridges.quoted(#"a "b" \c"#) == #""a \"b\" \\c""#)
    }
}

/// Connects to the Tor network through bridges for real. Run on its own (Tor starts once
/// per process): OPENLEMMY_TOR_BRIDGES_LIVE=1 swift test --filter "Tor bridges live"
@Suite("Tor bridges live", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_TOR_BRIDGES_LIVE"] == "1"), .serialized)
struct TorBridgesLiveTests {
    @Test func connectsThroughSnowflakeThenObfs4() async throws {
        let service = TorService.shared
        let folder = FileManager.default.temporaryDirectory.appending(path: "openlemmy-tor-bridges-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        // Snowflake from the start: Tor never contacts the Tor network directly.
        try service.start(dataDirectory: folder, bridges: BuiltInBridges.snowflake)
        _ = try await service.waitUntilReady(timeout: .seconds(300)) { print("snowflake: \($0.progress)% \($0.summary)") }
        try await expectBridgeInUse(BuiltInBridges.snowflake, service: service)

        // Switching while running, as the app does: network off, new bridges, network on.
        try service.setNetworkEnabled(false)
        try service.setBridges(BuiltInBridges.obfs4)
        try service.setNetworkEnabled(true)
        _ = try await service.waitUntilReady(timeout: .seconds(300)) { print("obfs4: \($0.progress)% \($0.summary)") }
        try await expectBridgeInUse(BuiltInBridges.obfs4, service: service)

        // And back to no bridges.
        try service.setNetworkEnabled(false)
        try service.setBridges([])
        try service.setNetworkEnabled(true)
        let port = try await service.waitUntilReady(timeout: .seconds(300))
        #expect(try await LemmyConnector(network: .tor(socksPort: port)).checkTor().isTor)
        let bridges = Set((BuiltInBridges.obfs4 + BuiltInBridges.snowflake).compactMap { $0.split(separator: " ").dropFirst(2).first.map(String.init) })
        #expect(try service.firstHops().isDisjoint(with: bridges))
        try service.setNetworkEnabled(false)
    }

    private func expectBridgeInUse(_ lines: [String], service: TorService) async throws {
        let wanted = Set(lines.compactMap { $0.split(separator: " ").dropFirst(2).first.map { String($0).uppercased() } })
        // A request through Tor first, so circuits exist; it must arrive from Tor.
        let port = try service.socksPort()
        let check = try await LemmyConnector(network: .tor(socksPort: port)).checkTor()
        #expect(check.isTor)
        let hops = try service.firstHops()
        print("first hops: \(hops.sorted())")
        #expect(!hops.isEmpty && hops.isSubset(of: wanted), "every circuit starts at one of the chosen bridges")
    }
}
