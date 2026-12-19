import Foundation
import Observation
import OpenLemmyKit
import OpenLemmyTor

/// The "Connect over Tor" switch and the state of the Tor client inside the app.
///
/// While the switch is on, the app's network is `.blocked` until Tor is connected, then goes
/// only through Tor's SOCKS port. It never falls back to a direct connection.
@MainActor
@Observable
final class TorModel {
    enum State: Equatable {
        case off
        case connecting(progress: Int, summary: String, warning: String?)
        case ready(socksPort: Int)
        case failed(String)
    }

    private(set) var isEnabled: Bool
    private(set) var state: State = .off
    /// Bridges for reaching the Tor network where it is blocked. Kept on this device.
    private(set) var bridges: BridgeSettings

    /// Called with the network the app must use from now on.
    @ObservationIgnored var onNetworkChange: ((NetworkConfiguration) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    static let enabledKey = "network.tor"
    static let bridgesKey = "network.tor.bridges"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        self.bridges = defaults.data(forKey: Self.bridgesKey)
            .flatMap { try? JSONDecoder().decode(BridgeSettings.self, from: $0) } ?? BridgeSettings()
    }

    var isReady: Bool {
        if case .ready = state { true } else { false }
    }

    /// What the app may use right now.
    var network: NetworkConfiguration {
        switch state {
        case let .ready(port): .tor(socksPort: port)
        default: isEnabled ? .blocked : .direct
        }
    }

    var version: String { TorService.shared.version }
    var transportsVersion: String { TorService.shared.transportsVersion }

    /// Saves the bridge choice. While Tor is on, it closes every connection and connects again
    /// through the new bridges; nothing is sent in between.
    func setBridges(_ new: BridgeSettings) {
        guard new != bridges else { return }
        bridges = new
        if let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: Self.bridgesKey) }
        guard isEnabled else { return }
        connectTask?.cancel()
        connectTask = nil
        state = .off
        connect()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            connect()
        } else {
            connectTask?.cancel()
            connectTask = nil
            if TorService.shared.isStarted {
                try? TorService.shared.setNetworkEnabled(false)
            }
            state = .off
            onNetworkChange?(.direct)
        }
    }

    /// Starts Tor if needed and waits for it. Nothing goes out until it is ready.
    func connect() {
        guard isEnabled, !isReady else { return }
        onNetworkChange?(.blocked)
        state = .connecting(progress: 0, summary: String(localized: "Starting Tor"), warning: nil)
        connectTask?.cancel()
        // The model lives as long as the app, so holding it here is fine.
        let model = self
        let bridgeLines = bridges.lines
        connectTask = Task {
            let service = TorService.shared
            do {
                let folder = try Self.dataDirectory()
                try await Task.detached {
                    if service.isStarted {
                        // Close what is open, then connect again with the current bridges.
                        try service.setNetworkEnabled(false)
                        try service.setBridges(bridgeLines)
                    } else {
                        // Bridges from the first moment: Tor never contacts the Tor network directly.
                        try service.start(dataDirectory: folder, bridges: bridgeLines)
                    }
                    try service.setNetworkEnabled(true)
                }.value
                // Switched off while Tor was starting: leave its network off too. (Only when
                // the switch is off: a newer connect may be running after a quick off and on.)
                if !model.isEnabled { try? service.setNetworkEnabled(false) }
                guard model.isEnabled, !Task.isCancelled else { return }
                let port = try await service.waitUntilReady { bootstrap in
                    Task { @MainActor in model.show(bootstrap) }
                }
                guard model.isEnabled, !Task.isCancelled else { return }
                model.state = .ready(socksPort: port)
                model.onNetworkChange?(.tor(socksPort: port))
            } catch is CancellationError {
            } catch {
                guard model.isEnabled, !Task.isCancelled else { return }
                model.state = .failed(error.localizedDescription)
            }
        }
    }

    private func show(_ bootstrap: TorService.Bootstrap) {
        guard case .connecting = state else { return }
        state = .connecting(progress: bootstrap.progress, summary: bootstrap.summary, warning: bootstrap.warning)
    }

    /// New circuits for everything that follows.
    func newIdentity() throws {
        try TorService.shared.newIdentity()
    }

    /// Application Support/Tor: Tor keeps its guard relays and directory cache here, which
    /// makes the next start much faster. Not backed up.
    private static func dataDirectory() throws -> URL {
        var folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
            .appending(path: "Tor", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }
}
