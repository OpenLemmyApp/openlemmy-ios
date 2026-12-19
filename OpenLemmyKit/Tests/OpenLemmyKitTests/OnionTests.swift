import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Onion services and browser checks")
struct OnionTests {
    static let blahaj = "lemmy.blahajs2dqh64ewbyj4jp7pnwz64br5dblj6edk7or4znsepkwofl4ad.onion"

    @Test func recognisesVersion3OnionAddresses() {
        #expect(OnionAddress.isOnion(Self.blahaj))
        #expect(OnionAddress.isOnion("2gzyxa5ihm7nsggfxnu52rck2vv4rvmdlkiu3zzui5du4xyclen53wid.onion"))
        #expect(!OnionAddress.isOnion("lemmy.world"))
        #expect(!OnionAddress.isOnion("short.onion"))
        #expect(!OnionAddress.isOnion("2gzyxa5ihm7nsggfxnu52rck2vv4rvmdlkiu3zzui5du4xyclen53wid.onion.evil.example"))
        // 1, 8, 9 and 0 are not base32.
        #expect(!OnionAddress.isOnion("1gzyxa5ihm7nsggfxnu52rck2vv4rvmdlkiu3zzui5du4xyclen53wid.onion"))
    }

    @Test func onionServicesUsePlainHTTPEverythingElseHTTPS() throws {
        #expect(OnionAddress.baseURL(host: Self.blahaj)?.absoluteString == "http://\(Self.blahaj)")
        #expect(OnionAddress.baseURL(host: "lemmy.world")?.absoluteString == "https://lemmy.world")
        #expect(LemmyV3Client(host: Self.blahaj, session: .shared).http.apiBase.absoluteString == "http://\(Self.blahaj)/api/v3")
        #expect(try LemmyConnector.normalizeHost("http://\(Self.blahaj)/") == Self.blahaj)
        #expect(throws: LemmyError.self) { try LemmyConnector.normalizeHost("typo.onion") }
    }

    @Test func plainHTTPIsOnlyAcceptedForOnionServices() {
        let onion = URL(string: "http://\(Self.blahaj)/api/v3/site")!
        #expect(RedirectGuard.allows(from: onion, to: URL(string: "http://\(Self.blahaj)/api/v3/site?x=1")!))
        #expect(!RedirectGuard.allows(from: onion, to: URL(string: "http://lemmy.world/")!))
        #expect(!RedirectGuard.allows(from: URL(string: "https://lemmy.world/")!, to: URL(string: "http://lemmy.world/")!))
        #expect(RedirectGuard.allows(from: URL(string: "https://lemmy.world/a")!, to: URL(string: "https://lemmy.world/b")!))
    }

    @Test func withoutTorOnionAddressesNeverGoOut() async throws {
        let session = NetworkConfiguration.direct.makeSession()
        do {
            _ = try await session.data(from: URL(string: "http://\(Self.blahaj)/")!)
            Issue.record("an onion request went out without Tor")
        } catch let error as URLError {
            #expect(error.code == .cannotFindHost)
        }
        // Ordinary hosts are not touched by the guard.
        #expect(!OnionGuardURLProtocol.canInit(with: URLRequest(url: URL(string: "https://lemmy.world/")!)))
        // A Tor session has no guard: Tor resolves onion addresses itself.
        let config = URLSessionConfiguration.default
        NetworkConfiguration.tor(socksPort: 9050).applyProxy(to: config)
        #expect(!(config.protocolClasses ?? []).contains { $0 == OnionGuardURLProtocol.self })
    }

    @Test func recognisesBrowserChecks() {
        func response(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://lemmy.example/api/v3/site")!, statusCode: status,
                            httpVersion: nil, headerFields: headers)!
        }
        #expect(HTTPClient.isBrowserCheck(response(403, ["cf-mitigated": "challenge"]), body: Data()))
        #expect(HTTPClient.isBrowserCheck(response(403, ["Server": "cloudflare"]), body: Data()))
        #expect(HTTPClient.isBrowserCheck(response(503, [:]), body: Data("<script src=\"/cdn-cgi/challenge-platform/x\">".utf8)))
        // An instance that is simply down, or a plain 403, is not a browser check.
        #expect(!HTTPClient.isBrowserCheck(response(503, ["Server": "nginx"]), body: Data("<h1>Bad gateway</h1>".utf8)))
        #expect(!HTTPClient.isBrowserCheck(response(502, ["Server": "cloudflare"]), body: Data()))
        #expect(!HTTPClient.isBrowserCheck(response(403, ["Server": "nginx"]), body: Data()))
    }
}
