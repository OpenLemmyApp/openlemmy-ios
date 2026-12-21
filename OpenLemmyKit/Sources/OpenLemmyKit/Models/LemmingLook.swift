import Foundation

/// The user's own lemming, made from parts (My Lemming). Kept on the device only.
///
/// Each part is a picture in the app's asset catalog, all drawn on the same square, so
/// stacking them in `layers` order makes the lemming. design/make_lemming.py draws them;
/// the asset names here must match what it writes (a test checks the catalog).
public struct LemmingLook: Codable, Sendable, Hashable {
    public enum Fur: String, Codable, Sendable, CaseIterable { case white, sand, grey, charcoal, orange, pink }
    /// The colour of the eyes and nose.
    public enum Gel: String, Codable, Sendable, CaseIterable { case blue, purple, green, teal, orange, red, pink, gold, graphite, ice }
    public enum Eyes: String, Codable, Sendable, CaseIterable { case normal, wink, happy, sleepy, surprised, angry, hearts, stars }
    public enum Mouth: String, Codable, Sendable, CaseIterable { case classic, smile, cat, grin, tongue, o, flat }
    public enum Cheeks: String, Codable, Sendable, CaseIterable { case none, blush, freckles }
    public enum Glasses: String, Codable, Sendable, CaseIterable { case none, round, sun, nerd, monocle }
    public enum Hat: String, Codable, Sendable, CaseIterable { case none, beanie, cap, crown, party, santa }
    /// The shared card's background. `none` is a dark one.
    public enum Background: String, Codable, Sendable, CaseIterable { case blue, sunset, mint, night, black, none }
    /// A light pattern over a background.
    public enum Texture: String, Codable, Sendable, CaseIterable { case none, dots, grid }

    public var name: String
    public var fur: Fur
    public var gel: Gel
    public var eyes: Eyes
    public var mouth: Mouth
    public var cheeks: Cheeks
    public var glasses: Glasses
    public var hat: Hat
    public var background: Background
    /// The pattern on the shared card.
    public var texture: Texture

    public init(name: String = "", fur: Fur = .white, gel: Gel = .blue, eyes: Eyes = .normal, mouth: Mouth = .classic,
                cheeks: Cheeks = .none, glasses: Glasses = .none, hat: Hat = .none, background: Background = .blue,
                texture: Texture = .none) {
        self.name = name
        self.fur = fur
        self.gel = gel
        self.eyes = eyes
        self.mouth = mouth
        self.cheeks = cheeks
        self.glasses = glasses
        self.hat = hat
        self.background = background
        self.texture = texture
    }

    private enum CodingKeys: String, CodingKey {
        case name, fur, gel, eyes, mouth, cheeks, glasses, hat, background, texture
    }

    /// Parts saved before a part existed take its default, so a lemming is never lost
    /// to an update.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = LemmingLook()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? base.name
        fur = try c.decodeIfPresent(Fur.self, forKey: .fur) ?? base.fur
        gel = try c.decodeIfPresent(Gel.self, forKey: .gel) ?? base.gel
        eyes = try c.decodeIfPresent(Eyes.self, forKey: .eyes) ?? base.eyes
        mouth = try c.decodeIfPresent(Mouth.self, forKey: .mouth) ?? base.mouth
        cheeks = try c.decodeIfPresent(Cheeks.self, forKey: .cheeks) ?? base.cheeks
        glasses = try c.decodeIfPresent(Glasses.self, forKey: .glasses) ?? base.glasses
        hat = try c.decodeIfPresent(Hat.self, forKey: .hat) ?? base.hat
        background = try c.decodeIfPresent(Background.self, forKey: .background) ?? base.background
        texture = try c.decodeIfPresent(Texture.self, forKey: .texture) ?? base.texture
    }

    /// Names may be up to this long.
    public static let nameLimit = 24

    /// True when the eyes are open, so they can blink.
    public var canBlink: Bool { [.normal, .surprised, .angry].contains(eyes) }

    /// Asset names to stack, back to front: the head alone, as the app shows it on a dark
    /// page; the background is painted under it. `blinking` shows the eyes shut.
    /// `softWhiskers` greys a white lemming's whiskers, for a picture with nothing behind
    /// it, where white ones could vanish.
    public func layers(blinking: Bool = false, softWhiskers: Bool = false) -> [String] {
        var names: [String] = []
        names.append("fur-\(fur.rawValue)")
        names.append(softWhiskers && fur == .white ? "whiskers-soft" : "whiskers")
        if cheeks != .none { names.append("cheeks-\(cheeks.rawValue)") }
        switch eyes {
        case .hearts, .stars: names.append("eyes-\(eyes.rawValue)")
        default:
            let shown = blinking && canBlink ? "closed" : eyes.rawValue
            names.append("eyes-\(shown)-\(gel.rawValue)")
        }
        if eyes == .sleepy { names.append("lids-\(fur.rawValue)") }
        if glasses != .none { names.append("glasses-\(glasses.rawValue)") }
        names.append("nose-\(mouth == .classic ? "classic" : "small")-\(gel.rawValue)")
        if mouth != .classic { names.append("mouth-\(mouth.rawValue)") }
        if hat != .none { names.append("hat-\(hat.rawValue)") }
        return names.map { "Lemming-\($0)" }
    }

    /// A lemming made of parts picked at random, keeping the name.
    public func shuffled<G: RandomNumberGenerator>(using generator: inout G) -> LemmingLook {
        var look = LemmingLook(name: name)
        look.fur = Fur.allCases.randomElement(using: &generator)!
        // Ice is for dark fur, where blue eyes would vanish.
        look.gel = look.fur == .charcoal ? .ice : Gel.allCases.filter { $0 != .ice }.randomElement(using: &generator)!
        look.eyes = Eyes.allCases.randomElement(using: &generator)!
        look.mouth = Mouth.allCases.randomElement(using: &generator)!
        // Extras now and then, not every time.
        look.cheeks = Bool.random(using: &generator) ? .none : Cheeks.allCases.randomElement(using: &generator)!
        look.glasses = Int.random(in: 0..<3, using: &generator) == 0 ? Glasses.allCases.randomElement(using: &generator)! : .none
        look.hat = Bool.random(using: &generator) ? Hat.allCases.randomElement(using: &generator)! : .none
        look.background = Background.allCases.randomElement(using: &generator)!
        look.texture = Texture.allCases.randomElement(using: &generator)!
        return look
    }

    // MARK: Storage

    public static func decode(_ data: Data) -> LemmingLook? {
        guard !data.isEmpty, var look = try? JSONDecoder().decode(LemmingLook.self, from: data) else { return nil }
        look.name = String(look.name.prefix(nameLimit))
        return look
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }
}
