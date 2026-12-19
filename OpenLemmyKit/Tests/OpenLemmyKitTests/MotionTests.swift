import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import OpenLemmyKit

@Suite("Moving pictures and videos")
struct MotionTests {
    /// A GIF whose frames show for `delays` seconds each.
    private func gif(width: Int = 40, height: Int = 20, delays: [Double]) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, delays.count, nil))
        for (index, delay) in delays.enumerated() {
            let context = try #require(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: Double(index) / Double(delays.count), green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let frame: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]]
            CGImageDestinationAddImage(destination, try #require(context.makeImage()), frame as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func gifFramesAndTiming() throws {
        let image = try #require(ImagePipeline.decodeFrames(try gif(delays: [0.5, 0.01, 0.25]), maxPixelSize: nil))
        #expect(image.frames.count == 3)
        #expect(image.pixelSize == CGSize(width: 40, height: 20))
        #expect(image.delays[0] == 0.5)
        #expect(image.delays[1] == 0.1, "very short delays count as 0.1 s, like in browsers")
        #expect(abs(image.duration - 0.85) < 0.001)
        #expect(image.frame(at: 0.1) === image.frames[0])
        #expect(image.frame(at: 0.55) === image.frames[1])
        #expect(image.frame(at: 0.7) === image.frames[2])
        #expect(image.frame(at: 0.85 + 0.1) === image.frames[0], "it loops")

        let still = try #require(ImagePipeline.decode(try gif(delays: [0.5, 0.5]), maxPixelSize: nil))
        #expect(!still.isAnimated, "without animated, only the first frame")
        #expect(still.frame(at: 3) === still.cgImage)
    }

    @Test func bigAnimationsAreShrunk() throws {
        // 60 frames of 1000×1000 would take about 240 MB.
        let data = try gif(width: 1000, height: 1000, delays: Array(repeating: 0.05, count: 60))
        let image = try #require(ImagePipeline.decodeFrames(data, maxPixelSize: nil))
        #expect(image.frames.count == 60)
        #expect(image.cost <= ImagePipeline.animationBudget)
        #expect(image.pixelSize.width >= 300, "smaller, but not a smudge")
    }

    @Test func animatedThroughThePipeline() async throws {
        let host = "img.gif.test"
        FakeServer.respond(on: host, json: try gif(delays: [0.1, 0.1]))
        let pipeline = ImagePipeline(session: FakeServer.session)
        let url = URL(string: "https://\(host)/cat.gif")!
        let moving = try await pipeline.image(url, maxPixelSize: 20, animated: true)
        #expect(moving.isAnimated)
        #expect(moving.pixelSize.width == 20)
        let still = try await pipeline.image(url, maxPixelSize: 20)
        #expect(!still.isAnimated, "kept apart from the moving one")
        #expect(pipeline.cached(url, maxPixelSize: 20, animated: true) === moving)
    }

    private func store(_ limit: Int64 = VideoStore.maxBytes) -> (VideoStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "videos-\(UUID().uuidString)")
        return (VideoStore(session: FakeServer.session, folder: folder, limit: limit), folder)
    }

    @Test func downloadsAndKeepsVideos() async throws {
        let host = "video.keep.test"
        let bytes = Data((0..<5000).map { UInt8($0 % 251) })
        FakeServer.respond(on: host, json: bytes)
        let (videos, folder) = store()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = URL(string: "https://\(host)/clip.mp4")!

        #expect(videos.kept(url) == nil)
        let file = try await videos.file(for: url)
        #expect(file.isFileURL)
        #expect(file.pathExtension == "mp4")
        #expect(try Data(contentsOf: file) == bytes)
        #expect(videos.kept(url) == file)
        _ = try await videos.file(for: url)
        #expect(FakeServer.requests(on: host).count == 1, "the second time comes from the kept file")
        #expect(FakeServer.requests(on: host)[0].headers["Authorization"] == nil)

        videos.removeAll()
        #expect(videos.kept(url) == nil)
    }

    @Test func refusesWhatItShouldNotPlay() async throws {
        let (small, folder) = store(1000)
        defer { try? FileManager.default.removeItem(at: folder) }
        FakeServer.respond(on: "video.big.test", json: Data(count: 5000))
        await #expect(throws: VideoStore.Failure.tooLarge) {
            try await small.file(for: URL(string: "https://video.big.test/a.mp4")!)
        }
        FakeServer.respond(on: "video.gone.test", status: 404, json: Data())
        await #expect(throws: VideoStore.Failure.http(404)) {
            try await small.file(for: URL(string: "https://video.gone.test/a.mp4")!)
        }
        await #expect(throws: VideoStore.Failure.unsupportedAddress) {
            try await small.file(for: URL(string: "file:///tmp/a.mp4")!)
        }
        #expect(small.kept(URL(string: "https://video.big.test/a.mp4")!) == nil)
    }

    @Test func whatPlaysInside() {
        #expect(VideoStore.canPlay(URL(string: "https://x.org/a.MP4")!))
        #expect(VideoStore.canPlay(URL(string: "https://x.org/a.mov")!))
        #expect(VideoStore.canPlay(URL(string: "https://x.org/watch")!, contentType: "video/mp4"))
        #expect(!VideoStore.canPlay(URL(string: "https://x.org/a.webm")!))
        #expect(!VideoStore.canPlay(URL(string: "https://x.org/a.mp4")!, contentType: "video/webm"))
        #expect(!VideoStore.canPlay(URL(string: "https://www.youtube.com/watch?v=x")!))
        #expect(!VideoStore.canPlay(URL(string: "ftp://x.org/a.mp4")!))
    }

    @Test func animatedImagesSetting() async throws {
        let v3json = #"{"my_user":{"local_user_view":{"local_user":{"enable_animated_images":false},"person":{"id":1,"name":"me"}}}}"#
        let v3 = try LemmyJSON.decoder.decode(V3.SettingsSiteResponse.self, from: Data(v3json.utf8))
        #expect(try v3.model().settings.display.animatedImages == false)
        #expect(try v3.model().settings.display.playsAnimations == false)
        let v4json = #"{"local_user_view":{"local_user":{"animated_images_enabled":true},"person":{"id":1,"name":"me"}}}"#
        #expect(try LemmyJSON.decoder.decode(V4.SettingsAccountResponse.self, from: Data(v4json.utf8)).model.display.animatedImages == true)
        #expect(DisplayPreferences().playsAnimations, "instances without the setting play them")

        let old = AccountSettings(display: DisplayPreferences(animatedImages: true))
        var new = old
        new.display.animatedImages = false
        let c3 = LemmyV3Client(host: "settings-anim.v3.test", token: "t", session: FakeServer.session)
        let c4 = LemmyV4Client(host: "settings-anim.v4.test", token: "t", session: FakeServer.session)
        for client in [c3, c4] as [any LemmyClient] {
            FakeServer.respond(on: client.host, json: Data("{}".utf8))
            try await client.saveAccountSettings(new, from: old)
        }
        func sent(_ host: String) throws -> [String: Any] {
            let request = try #require(FakeServer.requests(on: host).first)
            return try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        }
        #expect(try sent(c3.host).keys.sorted() == ["enable_animated_images"])
        #expect(try sent(c3.host)["enable_animated_images"] as? Bool == false)
        #expect(try sent(c4.host).keys.sorted() == ["animated_images_enabled"])
    }
}
