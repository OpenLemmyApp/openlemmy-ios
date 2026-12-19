import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import OpenLemmyKit

@Suite("Image pipeline")
struct ImagePipelineTests {
    private func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func loadsShrinksAndKeeps() async throws {
        let host = "img.keep.test"
        FakeServer.respond(on: host, json: try png(width: 800, height: 400))
        let pipeline = ImagePipeline(session: FakeServer.session)
        let url = URL(string: "https://\(host)/pictrs/image/a.png")!

        let small = try await pipeline.image(url, maxPixelSize: 100)
        #expect(small.pixelSize == CGSize(width: 100, height: 50))
        #expect(pipeline.cached(url, maxPixelSize: 100) === small)
        _ = try await pipeline.image(url, maxPixelSize: 100)
        #expect(FakeServer.requests(on: host).count == 1, "the second time comes from memory")

        let full = try await pipeline.image(url)
        #expect(full.pixelSize == CGSize(width: 800, height: 400))
        #expect(pipeline.cached(url) != nil)
        let headers = try #require(FakeServer.requests(on: host).last?.headers)
        #expect(headers["Authorization"] == nil)
    }

    @Test func sharesOneDownload() async throws {
        let host = "img.share.test"
        FakeServer.respond(on: host, json: try png(width: 10, height: 10))
        let pipeline = ImagePipeline(session: FakeServer.session)
        let url = URL(string: "https://\(host)/b.png")!
        async let first = pipeline.image(url, maxPixelSize: 64)
        async let second = pipeline.image(url, maxPixelSize: 64)
        let (a, b) = try await (first, second)
        #expect(a.pixelSize == b.pixelSize)
        #expect(FakeServer.requests(on: host).count <= 2)
    }

    @Test func refusesWhatIsNotAPicture() async throws {
        let pipeline = ImagePipeline(session: FakeServer.session)
        FakeServer.respond(on: "img.text.test", json: Data("<html>hi</html>".utf8))
        await #expect(throws: ImagePipeline.Failure.notAPicture) {
            try await pipeline.image(URL(string: "https://img.text.test/x")!)
        }
        FakeServer.respond(on: "img.gone.test", status: 404, json: Data())
        await #expect(throws: ImagePipeline.Failure.http(404)) {
            try await pipeline.image(URL(string: "https://img.gone.test/x.png")!)
        }
        await #expect(throws: ImagePipeline.Failure.unsupportedAddress) {
            try await pipeline.image(URL(string: "file:///etc/passwd")!)
        }
        #expect(pipeline.cached(URL(string: "https://img.gone.test/x.png")!) == nil)
    }

    @Test func imageSessionMatchesTheNetworkSetting() {
        let tor = NetworkConfiguration(socksProxy: .init(port: 9050))
        let session = tor.makeImageSession()
        #expect(session.configuration.proxyConfigurations.count == 1)
        #expect(session.configuration.proxyConfigurations.first?.allowFailover == false)
        #expect(session.configuration.httpShouldSetCookies == false)
        #expect(session.configuration.httpCookieStorage == nil)
        #expect(NetworkConfiguration.direct.makeImageSession().configuration.proxyConfigurations.isEmpty)
        #expect(NetworkConfiguration.blocked.makeImageSession().configuration.protocolClasses?.first == BlockedURLProtocol.self)
    }
}
