import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Media never reaches into the home network")
struct LocalAddressTests {
    @Test(arguments: [
        "localhost", "printer.local", "printer.local.", "127.0.0.1", "127.1", "2130706433", "0x7f.0.0.1",
        "10.0.0.1", "172.16.5.4", "172.31.255.255", "192.168.1.1", "169.254.169.254", "100.64.0.1",
        "0.0.0.0", "224.0.0.251", "255.255.255.255", "::1", "[::1]", "::", "fd00::1", "fe80::1",
        "::ffff:192.168.0.1", "::ffff:c0a8:1",
    ])
    func refusesLocal(_ host: String) {
        #expect(LocalAddress.isLocal(host: host))
    }

    @Test(arguments: [
        "lemmy.world", "lemmy10.localhost", "localhost.example", "local.example", "8.8.8.8", "172.32.0.1",
        "192.169.0.1", "100.128.0.1", "2001:4860:4860::8888", "123.example", "1password.com",
    ])
    func allowsPublic(_ host: String) {
        #expect(!LocalAddress.isLocal(host: host))
    }

    @Test func picturesFromLocalAddressesAreNotFetched() async {
        let pipeline = ImagePipeline(network: .blocked)
        await #expect(throws: ImagePipeline.Failure.self) {
            _ = try await pipeline.image(URL(string: "http://192.168.1.1/logo.png")!)
        }
    }

    @Test func instanceSessionsKeepNoCookies() {
        let config = NetworkConfiguration.direct.makeSession().configuration
        #expect(config.httpCookieStorage == nil)
        #expect(config.httpShouldSetCookies == false)
        #expect(config.httpCookieAcceptPolicy == .never)
    }
}
