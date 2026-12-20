import Foundation

// Version-independent models. The v3 and v4 adapters both map their responses into these,
// so the UI never needs to know which API an instance speaks.

public enum APIVersion: String, Sendable, Codable, Hashable {
    case v3, v4
}

public enum Vote: Int, Sendable, Codable, Hashable {
    case down = -1
    case none = 0
    case up = 1

    /// Tapping the same arrow again removes the vote.
    public func toggled(_ tapped: Vote) -> Vote {
        self == tapped ? .none : tapped
    }
}

public struct Person: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var displayName: String?
    public var avatarURL: URL?
    public var actorID: URL?
    public var isLocal: Bool
    public var isBot: Bool
    public var isAdmin: Bool
    public var isModerator: Bool
    public var instanceID: Int?
    /// Your private note about this person (Lemmy 1.0 and later).
    public var note: String?
    /// Banned from the community of the post or comment this came with.
    public var isBannedFromCommunity = false

    public init(
        id: Int, name: String, displayName: String? = nil, avatarURL: URL? = nil,
        actorID: URL? = nil, isLocal: Bool = true, isBot: Bool = false,
        isAdmin: Bool = false, isModerator: Bool = false, instanceID: Int? = nil, note: String? = nil
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.actorID = actorID
        self.isLocal = isLocal
        self.isBot = isBot
        self.isAdmin = isAdmin
        self.isModerator = isModerator
        self.instanceID = instanceID
        self.note = note
    }

    public var host: String? { actorID?.host() }
    /// `name@host`, the way people are addressed across the fediverse.
    public var fullName: String { host.map { "\(name)@\($0)" } ?? name }
    public var shownName: String { displayName ?? name }
}

public struct Community: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var title: String
    public var summary: String?
    public var iconURL: URL?
    public var bannerURL: URL?
    public var actorID: URL?
    public var isNSFW: Bool
    public var isLocal: Bool
    public var subscribers: Int?
    public var instanceID: Int?
    /// Taken down by an admin; only admins still see it.
    public var isRemoved = false

    public init(
        id: Int, name: String, title: String, summary: String? = nil, iconURL: URL? = nil,
        bannerURL: URL? = nil, actorID: URL? = nil, isNSFW: Bool = false,
        isLocal: Bool = true, subscribers: Int? = nil, instanceID: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.title = title
        self.summary = summary
        self.iconURL = iconURL
        self.bannerURL = bannerURL
        self.actorID = actorID
        self.isNSFW = isNSFW
        self.isLocal = isLocal
        self.subscribers = subscribers
        self.instanceID = instanceID
    }

    public var host: String? { actorID?.host() }
    /// `name@host`, the form used in links like `!memes@lemmy.world`.
    public var fullName: String { host.map { "\(name)@\($0)" } ?? name }
}

public enum SubscriptionState: Sendable, Hashable {
    case notSubscribed, pending, subscribed
}

public struct ImageSize: Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var aspectRatio: Double { height == 0 ? 1 : Double(width) / Double(height) }
}

public struct Post: Identifiable, Hashable, Sendable {
    public var id: Int
    public var title: String
    public var body: String?
    public var url: URL?
    public var thumbnailURL: URL?
    public var imageSize: ImageSize?
    public var urlContentType: String?
    public var altText: String?
    public var embedTitle: String?
    public var embedDescription: String?
    public var embedVideoURL: URL?
    public var apID: URL?
    public var published: Date
    public var updated: Date?
    public var isNSFW: Bool
    public var isLocked: Bool
    public var isRemoved: Bool
    public var isDeleted: Bool
    public var isFeaturedInCommunity: Bool
    public var isFeaturedOnInstance: Bool

    public var creator: Person
    public var community: Community

    public var score: Int
    public var upvotes: Int
    public var downvotes: Int
    public var commentCount: Int
    public var unreadComments: Int?

    public var myVote: Vote
    public var isSaved: Bool
    public var isRead: Bool
    public var isHidden: Bool
    public var subscription: SubscriptionState?
    /// Lemmy 1.0 and later.
    public var tags: [PostTag]
    public var notifications: PostNotifications

    public init(
        id: Int, title: String, body: String? = nil, url: URL? = nil, thumbnailURL: URL? = nil,
        imageSize: ImageSize? = nil, urlContentType: String? = nil, altText: String? = nil,
        embedTitle: String? = nil, embedDescription: String? = nil, embedVideoURL: URL? = nil,
        apID: URL? = nil, published: Date, updated: Date? = nil, isNSFW: Bool = false,
        isLocked: Bool = false, isRemoved: Bool = false, isDeleted: Bool = false,
        isFeaturedInCommunity: Bool = false, isFeaturedOnInstance: Bool = false,
        creator: Person, community: Community, score: Int = 0, upvotes: Int = 0,
        downvotes: Int = 0, commentCount: Int = 0, unreadComments: Int? = nil,
        myVote: Vote = .none, isSaved: Bool = false, isRead: Bool = false,
        isHidden: Bool = false, subscription: SubscriptionState? = nil, tags: [PostTag] = [],
        notifications: PostNotifications = .repliesAndMentions
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.url = url
        self.thumbnailURL = thumbnailURL
        self.imageSize = imageSize
        self.urlContentType = urlContentType
        self.altText = altText
        self.embedTitle = embedTitle
        self.embedDescription = embedDescription
        self.embedVideoURL = embedVideoURL
        self.apID = apID
        self.published = published
        self.updated = updated
        self.isNSFW = isNSFW
        self.isLocked = isLocked
        self.isRemoved = isRemoved
        self.isDeleted = isDeleted
        self.isFeaturedInCommunity = isFeaturedInCommunity
        self.isFeaturedOnInstance = isFeaturedOnInstance
        self.creator = creator
        self.community = community
        self.score = score
        self.upvotes = upvotes
        self.downvotes = downvotes
        self.commentCount = commentCount
        self.unreadComments = unreadComments
        self.myVote = myVote
        self.isSaved = isSaved
        self.isRead = isRead
        self.isHidden = isHidden
        self.subscription = subscription
        self.tags = tags
        self.notifications = notifications
    }

    /// NSFW if either the post or its community is marked so.
    public var needsNSFWGuard: Bool { isNSFW || community.isNSFW }

    public var media: PostMedia { PostMedia(post: self) }

    /// The post itself is a picture or a video, not a link or text.
    public var isPictureOrVideo: Bool {
        switch media {
        case .image, .video: true
        default: false
        }
    }

    /// What a feed card shows: the post's own media, or for a text post the first picture
    /// in its body.
    public var feedMedia: PostMedia {
        let own = media
        guard case .none = own, let body, body.contains("!["), let image = Markdown.firstImage(in: body) else { return own }
        return .image(image)
    }

    /// Applies a vote locally so the UI can update before the server answers.
    public func applyingVote(_ newVote: Vote) -> Post {
        var copy = self
        let delta = newVote.rawValue - myVote.rawValue
        copy.score += delta
        if myVote == .up { copy.upvotes -= 1 }
        if myVote == .down { copy.downvotes -= 1 }
        if newVote == .up { copy.upvotes += 1 }
        if newVote == .down { copy.downvotes += 1 }
        copy.myVote = newVote
        return copy
    }
}

/// What a post shows besides its title.
public enum PostMedia: Hashable, Sendable {
    case none
    case image(URL)
    case video(URL)
    case link(URL, thumbnail: URL?)

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "avif", "heic"]
    private static let videoExtensions: Set<String> = ["mp4", "webm", "mov", "m4v"]

    init(post: Post) {
        guard let url = post.url else {
            self = .none
            return
        }
        let ext = url.pathExtension.lowercased()
        let type = post.urlContentType?.lowercased() ?? ""
        if let video = Self.knownHostVideo(url) {
            self = .video(video)
        } else if type.hasPrefix("image/") || Self.imageExtensions.contains(ext) {
            self = .image(url)
        } else if type.hasPrefix("video/") || Self.videoExtensions.contains(ext) {
            self = .video(url)
        } else if let video = post.embedVideoURL,
                  Self.videoExtensions.contains(video.pathExtension.lowercased()) {
            self = .video(video)
        } else {
            self = .link(url, thumbnail: post.thumbnailURL)
        }
    }

    /// Links to a page that only wraps a video file on the same host. Imgur's `.gifv` page
    /// plays `<same name>.mp4` from i.imgur.com, so the app asks for that file directly and
    /// no other site is contacted.
    static func knownHostVideo(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(),
              host == "i.imgur.com" || host == "imgur.com",
              url.pathExtension.lowercased() == "gifv" else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        // Imgur ids are short and plain; anything else is not rewritten.
        guard !name.isEmpty, name.count <= 16, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }
        return URL(string: "https://i.imgur.com/\(name).mp4")
    }
}

public struct Comment: Identifiable, Hashable, Sendable {
    public var id: Int
    public var postID: Int
    public var content: String
    /// Ancestor ids from the root, ending with this comment's own id (`0` is dropped).
    public var path: [Int]
    public var published: Date
    public var updated: Date?
    public var isDeleted: Bool
    public var isRemoved: Bool
    public var isDistinguished: Bool
    /// No new replies under it, except from moderators (Lemmy 1.0 and later).
    public var isLocked: Bool
    public var apID: URL?

    public var creator: Person
    public var score: Int
    public var upvotes: Int
    public var downvotes: Int
    public var childCount: Int

    public var myVote: Vote
    public var isSaved: Bool
    /// The post this comment belongs to, when the comment is shown on its own.
    public var context: CommentContext?

    public init(
        id: Int, postID: Int, content: String, path: [Int], published: Date,
        updated: Date? = nil, isDeleted: Bool = false, isRemoved: Bool = false,
        isDistinguished: Bool = false, isLocked: Bool = false, apID: URL? = nil, creator: Person,
        score: Int = 0, upvotes: Int = 0, downvotes: Int = 0, childCount: Int = 0, myVote: Vote = .none,
        isSaved: Bool = false
    ) {
        self.id = id
        self.postID = postID
        self.content = content
        self.path = path
        self.published = published
        self.updated = updated
        self.isDeleted = isDeleted
        self.isRemoved = isRemoved
        self.isDistinguished = isDistinguished
        self.isLocked = isLocked
        self.apID = apID
        self.creator = creator
        self.score = score
        self.upvotes = upvotes
        self.downvotes = downvotes
        self.childCount = childCount
        self.myVote = myVote
        self.isSaved = isSaved
    }

    /// Lemmy paths look like `0.12.57`; the leading `0` is the virtual root.
    static func parsePath(_ raw: String) -> [Int] {
        raw.split(separator: ".").compactMap { Int($0) }.filter { $0 != 0 }
    }

    public var parentID: Int? { path.count >= 2 ? path[path.count - 2] : nil }
    /// 0 for top-level comments.
    public var depth: Int { max(path.count - 1, 0) }

    public func applyingVote(_ newVote: Vote) -> Comment {
        var copy = self
        copy.score += newVote.rawValue - myVote.rawValue
        if myVote == .up { copy.upvotes -= 1 }
        if myVote == .down { copy.downvotes -= 1 }
        if newVote == .up { copy.upvotes += 1 }
        if newVote == .down { copy.downvotes += 1 }
        copy.myVote = newVote
        return copy
    }
}

public enum RegistrationMode: String, Sendable, Codable, Hashable {
    case open, requireApplication, requireInvitation, closed, unknown

    init(raw: String?) {
        switch raw?.lowercased().replacingOccurrences(of: "_", with: "") {
        case "open": self = .open
        case "requireapplication": self = .requireApplication
        case "requireinvitation": self = .requireInvitation
        case "closed": self = .closed
        default: self = .unknown
        }
    }
}

/// What an instance says about itself.
public struct InstanceInfo: Hashable, Sendable {
    public var host: String
    public var name: String
    public var summary: String?
    public var sidebar: String?
    public var iconURL: URL?
    public var bannerURL: URL?
    public var version: String
    public var apiVersion: APIVersion
    public var registrationMode: RegistrationMode
    public var allowsNSFW: Bool
    public var captchaEnabled: Bool
    public var emailVerificationRequired: Bool
    public var applicationQuestion: String?
    public var activeUsersMonth: Int?
    /// How long a username may be here.
    public var usernameLength: ClosedRange<Int>
    /// "Sign in with …" services, Lemmy 1.0 and later.
    public var oauthProviders: [OAuthProvider] = []
    /// False when those services can sign in only people who already have an account here.
    public var oauthSignUpOpen = false

    public init(
        host: String, name: String, summary: String? = nil, sidebar: String? = nil,
        iconURL: URL? = nil, bannerURL: URL? = nil, version: String, apiVersion: APIVersion,
        registrationMode: RegistrationMode = .unknown, allowsNSFW: Bool = false,
        captchaEnabled: Bool = false, emailVerificationRequired: Bool = false,
        applicationQuestion: String? = nil, activeUsersMonth: Int? = nil,
        usernameLength: ClosedRange<Int> = 3...20
    ) {
        self.host = host
        self.name = name
        self.summary = summary
        self.sidebar = sidebar
        self.iconURL = iconURL
        self.bannerURL = bannerURL
        self.version = version
        self.apiVersion = apiVersion
        self.registrationMode = registrationMode
        self.allowsNSFW = allowsNSFW
        self.captchaEnabled = captchaEnabled
        self.emailVerificationRequired = emailVerificationRequired
        self.applicationQuestion = applicationQuestion
        self.activeUsersMonth = activeUsersMonth
        self.usernameLength = usernameLength
    }
}

/// The signed-in user's own profile and preferences.
public struct MyUser: Hashable, Sendable {
    public var person: Person
    public var isAdmin: Bool
    public var showNSFW: Bool
    public var blurNSFW: Bool
    public var follows: [Community]
    public var moderates: [Community]
    /// Communities and people you blocked, in the order the instance lists them.
    public var blockedCommunities: [Community]
    public var blockedPeople: [Person]
    public var blockedInstances: [BlockedInstance]
    public var display: DisplayPreferences

    public var blockedCommunityIDs: Set<Int> { Set(blockedCommunities.map(\.id)) }
    public var blockedPersonIDs: Set<Int> { Set(blockedPeople.map(\.id)) }

    public init(
        person: Person, isAdmin: Bool = false, showNSFW: Bool = false, blurNSFW: Bool = true,
        follows: [Community] = [], moderates: [Community] = [],
        blockedCommunities: [Community] = [], blockedPeople: [Person] = [],
        blockedInstances: [BlockedInstance] = [], display: DisplayPreferences = DisplayPreferences()
    ) {
        self.person = person
        self.isAdmin = isAdmin
        self.showNSFW = showNSFW
        self.blurNSFW = blurNSFW
        self.follows = follows
        self.moderates = moderates
        self.blockedCommunities = blockedCommunities
        self.blockedPeople = blockedPeople
        self.blockedInstances = blockedInstances
        self.display = display
    }
}

public struct LoginResult: Hashable, Sendable {
    public var token: String?
    public var registrationCreated: Bool
    public var verifyEmailSent: Bool

    public init(token: String?, registrationCreated: Bool = false, verifyEmailSent: Bool = false) {
        self.token = token
        self.registrationCreated = registrationCreated
        self.verifyEmailSent = verifyEmailSent
    }
}

/// One page of results plus the cursor for the next one.
public struct Page<Item: Sendable>: Sendable {
    public var items: [Item]
    public var nextCursor: String?

    public init(items: [Item], nextCursor: String?) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

extension Page: Equatable where Item: Equatable {}
