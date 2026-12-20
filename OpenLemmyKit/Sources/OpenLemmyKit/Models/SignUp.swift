import Foundation

/// What a new account needs. Leave out what the instance does not ask for.
public struct SignUpForm: Sendable {
    public var username: String
    public var password: String
    public var email: String?
    /// The answer to the instance's application question.
    public var answer: String?
    public var captchaID: String?
    public var captchaAnswer: String?
    /// Lemmy 1.0 instances can be open to invited people only.
    public var inviteCode: String?
    /// The account's `show_nsfw` from the start. It can be changed later in the account's
    /// content settings too.
    public var showNSFW: Bool

    public init(
        username: String, password: String, email: String? = nil, answer: String? = nil,
        captchaID: String? = nil, captchaAnswer: String? = nil, inviteCode: String? = nil,
        showNSFW: Bool = false
    ) {
        self.showNSFW = showNSFW
        self.username = username
        self.password = password
        self.email = email
        self.answer = answer
        self.captchaID = captchaID
        self.captchaAnswer = captchaAnswer
        self.inviteCode = inviteCode
    }
}

/// A picture (and a recording) of letters to type over. An instance accepts each one only
/// once, right or wrong, so get a new one after every failed attempt.
public struct Captcha: Sendable, Hashable, Identifiable {
    public let id: String
    public let png: Data
    /// Empty when the instance has no recording.
    public let wav: Data

    init?(id: String, png: String, wav: String?) {
        guard let image = Self.decode(png), !image.isEmpty else { return nil }
        self.id = id
        self.png = image
        self.wav = wav.flatMap(Self.decode) ?? Data()
    }

    /// Lemmy sends the recording without the `=` at the end, which Foundation insists on.
    private static func decode(_ text: String) -> Data? {
        let bare = text.filter { !$0.isWhitespace && $0 != "=" }
        return Data(base64Encoded: bare + String(repeating: "=", count: (4 - bare.count % 4) % 4))
    }
}

/// What Lemmy accepts as a username: letters of one alphabet, digits and `_`.
public enum UsernameRules {
    public static func isValid(_ name: String, length: ClosedRange<Int>) -> Bool {
        let scalars = name.unicodeScalars
        guard length.contains(scalars.count) else { return false }
        let letters = scalars.filter { !("0"..."9").contains($0) && $0 != "_" }
        return letters.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }
            || letters.allSatisfy(isArabic) || letters.allSatisfy(isCyrillic)
    }

    // The main blocks. The server has the last word on rarer letters.
    private static func isArabic(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic && (0x0600...0x06FF).contains(scalar.value)
    }
    private static func isCyrillic(_ scalar: Unicode.Scalar) -> Bool {
        (0x0400...0x052F).contains(scalar.value) && scalar.properties.isAlphabetic
    }
}

/// Makes usernames that say nothing about the person: not their name, language or country.
/// Everyone draws from the same list, on the device, with the system's secure random source.
public enum UsernameGenerator {
    /// Like `quiet_harbor_482`. Falls back to random letters where that would not fit.
    public static func words(maxLength: Int) -> String {
        for _ in 0..<50 {
            let name = "\(adjectives.randomElement()!)_\(nouns.randomElement()!)_\(Int.random(in: 100...999))"
            if name.count <= maxLength { return name }
        }
        return letters(maxLength: maxLength)
    }

    /// Like `k7w2mq9xtb`, starting with a letter. Leaves out 0, 1, l and o, which look alike.
    public static func letters(maxLength: Int) -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyz"), digits = Array("23456789")
        let rest = (1..<max(1, min(12, maxLength))).map { _ in (letters + digits).randomElement()! }
        return String([letters.randomElement()!] + rest)
    }

    static let adjectives = """
        amber ample autumn bold brave breezy bright brisk bronze calm candid cheery civil clear clever cloudy \
        coastal copper coral cosmic cozy crisp curious dapper daring dewy distant dusky eager early earnest easy \
        elder epic even fabled fair famous fancy fast festive fleet fluent fond fresh frosty gentle giant gifted \
        glad gleeful golden grand green handy happy hardy hazel hidden honest humble icy indigo ivory jade jolly \
        keen kind lively loyal lucid lucky lunar maple marble mellow merry mighty misty modest mossy neat nimble \
        noble northern olive open orange patient plain playful polar polite proud quick quiet rapid rustic sandy \
        scarlet serene sharp shiny silent silver simple snowy solar spry steady still stormy sunny swift tidy \
        tranquil upbeat velvet vivid warm wild windy winter wise witty young zesty
        """.split(separator: " ").map(String.init).filter { $0.count <= 7 }

    static let nouns = """
        acorn anchor apple arch atlas badger bamboo basin bay beacon beaver birch bison boulder breeze bridge brook \
        cabin cactus canoe canyon castle cedar cherry cliff cloud clover comet compass coral cove crane creek \
        cricket delta desert dune eagle elm ember falcon fern field finch fjord flint forest fossil fox garden \
        geyser glacier grove harbor hawk heron hill island ivy jasmine jungle kayak kettle lagoon lake lantern lark \
        leaf ledge lemon lily lotus maple marsh meadow meteor moon moss mountain nebula oak oasis ocean orchard \
        orchid otter owl panda pebble pepper pine planet plum pond poplar prairie quartz rabbit raven reef ridge \
        river robin rocket sable sail salmon seal shore sparrow spruce star stone storm summit sunset swan thistle \
        tiger trail tulip tundra valley violet walnut wave willow wren zephyr
        """.split(separator: " ").map(String.init).filter { $0.count <= 8 }
}
