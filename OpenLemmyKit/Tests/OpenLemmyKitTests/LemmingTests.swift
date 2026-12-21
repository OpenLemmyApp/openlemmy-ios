import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("My Lemming")
struct LemmingTests {
    private static let catalog = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "OpenLemmy/Resources/Assets.xcassets/Lemming")

    /// Every look the parts can make, one part at a time, plus the parts that depend on
    /// each other (eyes and nose by colour, lids and whiskers by fur).
    private static var looks: [LemmingLook] {
        var all: [LemmingLook] = []
        for fur in LemmingLook.Fur.allCases {
            for background in LemmingLook.Background.allCases {
                all.append(LemmingLook(fur: fur, eyes: .sleepy, background: background))
            }
        }
        for gel in LemmingLook.Gel.allCases {
            for eyes in LemmingLook.Eyes.allCases {
                for mouth in LemmingLook.Mouth.allCases {
                    all.append(LemmingLook(gel: gel, eyes: eyes, mouth: mouth))
                }
            }
        }
        for cheeks in LemmingLook.Cheeks.allCases { all.append(LemmingLook(cheeks: cheeks)) }
        for glasses in LemmingLook.Glasses.allCases { all.append(LemmingLook(glasses: glasses)) }
        for hat in LemmingLook.Hat.allCases { all.append(LemmingLook(hat: hat)) }
        return all
    }

    @Test func everyLayerIsInTheCatalog() {
        var missing = Set<String>()
        for look in Self.looks {
            for name in look.layers() + look.layers(blinking: true) {
                let file = Self.catalog.appending(path: "\(name).imageset/\(name).pdf")
                if !FileManager.default.fileExists(atPath: file.path()) { missing.insert(name) }
            }
        }
        #expect(missing.isEmpty, "missing: \(missing.sorted())")
    }

    @Test func stacksBackToFront() {
        let look = LemmingLook(fur: .sand, gel: .red, eyes: .sleepy, mouth: .grin, cheeks: .blush,
                               glasses: .round, hat: .crown, background: .mint)
        #expect(look.layers() == [
            "Lemming-bg-mint", "Lemming-fur-sand", "Lemming-whiskers", "Lemming-cheeks-blush",
            "Lemming-eyes-sleepy-red", "Lemming-lids-sand", "Lemming-glasses-round",
            "Lemming-nose-small-red", "Lemming-mouth-grin", "Lemming-hat-crown",
        ])
        // The logo's own face: no mouth, the big nose.
        #expect(LemmingLook().layers() == ["Lemming-bg-blue", "Lemming-fur-white", "Lemming-whiskers",
                                           "Lemming-eyes-normal-blue", "Lemming-nose-classic-blue"])
        #expect(LemmingLook(background: .none).layers().contains("Lemming-whiskers-soft"))
    }

    @Test func blinksOnlyOpenEyes() {
        #expect(LemmingLook(eyes: .normal).layers(blinking: true).contains("Lemming-eyes-closed-blue"))
        #expect(LemmingLook(eyes: .wink).layers(blinking: true).contains("Lemming-eyes-wink-blue"))
        #expect(LemmingLook(eyes: .hearts).layers(blinking: true).contains("Lemming-eyes-hearts"))
    }

    @Test func keepsAndTrims() throws {
        let look = LemmingLook(name: "Mırmır", fur: .orange, hat: .party)
        #expect(LemmingLook.decode(look.encoded()) == look)
        #expect(LemmingLook.decode(Data()) == nil)
        #expect(LemmingLook.decode(Data("{\"fur\":\"plaid\"}".utf8)) == nil)
        var long = look
        long.name = String(repeating: "a", count: 100)
        #expect(LemmingLook.decode(long.encoded())?.name.count == LemmingLook.nameLimit)
    }

    @Test func shuffleKeepsTheName() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            let look = LemmingLook(name: "Pip").shuffled(using: &generator)
            #expect(look.name == "Pip")
            #expect(look.background != .none)
            if look.fur == .charcoal { #expect(look.gel == .ice) }
        }
    }
}
