import Foundation
import Testing
@testable import OpenLemmyKit
@testable import OpenLemmyTor

@Suite("Tor")
struct TorTests {
    @Test func readsTorStatusLines() {
        let fields = TorService.keywords(#"status/bootstrap-phase=NOTICE BOOTSTRAP PROGRESS=75 TAG=enough_dirinfo SUMMARY="Loaded enough directory info to build circuits""#)
        #expect(fields["PROGRESS"] == "75")
        #expect(fields["TAG"] == "enough_dirinfo")
        #expect(fields["SUMMARY"] == "Loaded enough directory info to build circuits")
    }

    @Test func blockedNetworkSendsNothing() async throws {
        // The blocked session fails before any connection is made, even to a real address.
        let connector = LemmyConnector(network: .blocked)
        let error = await #expect(throws: LemmyError.self) {
            _ = try await connector.connect(to: "lemmy.world")
        }
        guard case let .transport(message)? = error else {
            Issue.record("expected a transport error, got \(String(describing: error))")
            return
        }
        #expect(message.contains("Tor"))
        // Images and videos too.
        let image = await #expect(throws: (any Error).self) {
            _ = try await ImagePipeline(network: .blocked).image(URL(string: "https://lemmy.world/pictrs/image/x.png")!, maxPixelSize: 100)
        }
        #expect(image != nil)
    }

    @Test func torSessionsUseTheProxyWithoutFallback() {
        let network = NetworkConfiguration.tor(socksPort: 9150)
        for config in [URLSessionConfiguration.default, URLSessionConfiguration.default] {
            network.applyProxy(to: config)
            #expect(config.proxyConfigurations.count == 1)
            #expect(config.proxyConfigurations.first?.allowFailover == false)
        }
        let direct = URLSessionConfiguration.default
        NetworkConfiguration.direct.applyProxy(to: direct)
        #expect(direct.proxyConfigurations.isEmpty)
    }
}

/// Starts the real Tor client and goes through it. Needs the internet and takes up to a
/// minute or two. Run with `OPENLEMMY_TOR_LIVE=1 swift test --filter "Tor live"`.
@Suite("Tor live", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_TOR_LIVE"] == "1"), .serialized)
struct TorLiveTests {
    @Test func everythingGoesThroughTor() async throws {
        // A proxy that isn't there must not mean "go direct".
        let nowhere = LemmyConnector(network: NetworkConfiguration(socksProxy: .init(port: 9)))
        await #expect(throws: (any Error).self) { _ = try await nowhere.checkTor() }

        let service = TorService.shared
        let folder = FileManager.default.temporaryDirectory.appending(path: "openlemmy-tor-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try service.start(dataDirectory: folder)
        #expect(service.version.hasPrefix("tor 0.4.9"))
        let port = try await service.waitUntilReady(timeout: .seconds(180)) { print("tor: \($0.progress)% \($0.summary)") }

        let connector = LemmyConnector(network: .tor(socksPort: port))
        let check = try await connector.checkTor()
        #expect(check.isTor, "check.torproject.org saw \(check.ip)")

        // SafeSocks refuses addresses given as IP numbers, so a name the phone resolved
        // itself can't go out. That the check above worked shows host names reach Tor.
        let byNumber = LemmyConnector(network: .tor(socksPort: port))
        await #expect(throws: (any Error).self) { _ = try await byNumber.connect(to: "1.1.1.1") }

        // A real instance and a picture, read-only.
        let (client, info) = try await connector.connect(to: "lemmy.world")
        #expect(!info.name.isEmpty)
        let page = try await client.posts(PostQuery(listing: .all, sort: .top(.week), limit: 3))
        #expect(!page.items.isEmpty)
        let icon = try #require(info.iconURL)
        let picture = try await ImagePipeline(network: .tor(socksPort: port)).image(icon, maxPixelSize: 64)
        #expect(picture.pixelSize.width > 0)

        // An instance's onion service (lemmy.blahaj.zone's, from its Onion-Location header),
        // over plain HTTP inside Tor, read-only.
        let (onionClient, onionInfo) = try await connector.connect(to: OnionTests.blahaj)
        #expect(!onionInfo.name.isEmpty)
        let onionPage = try await onionClient.posts(PostQuery(listing: .local, sort: .new, limit: 3))
        #expect(!onionPage.items.isEmpty)

        // RedGifs through Tor, only when asked for (OPENLEMMY_REDGIFS_LIVE=1).
        if RedGifsLiveTests.wanted {
            try await RedGifsLiveTests.check(network: .tor(socksPort: port))
        }

        // Off closes the network: requests fail instead of going direct.
        try service.setNetworkEnabled(false)
        await #expect(throws: (any Error).self) { _ = try await connector.checkTor() }
        try service.setNetworkEnabled(true)
        _ = try await service.waitUntilReady()
        try service.newIdentity()
    }
}
