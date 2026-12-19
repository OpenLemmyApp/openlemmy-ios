import SwiftUI
import OpenLemmyKit

/// Choices about the app itself, kept on this device for every account.
enum AppPrefs {
    enum Theme: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: String(localized: "Same as the phone")
            case .light: String(localized: "Light")
            case .dark: String(localized: "Dark")
            }
        }

        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    static let themeKey = "app.theme"
    static let startFeedKey = "app.startFeed"
    static let postSortKey = "app.postSort"
    static let commentSortKey = "app.commentSort"

    /// The feed Home opens on. All by default: Subscribed is empty for a new account.
    static var startFeed: ListingType {
        UserDefaults.standard.string(forKey: startFeedKey).flatMap(ListingType.init(rawValue:)) ?? .all
    }

    static var postSort: PostSort {
        get {
            UserDefaults.standard.data(forKey: postSortKey)
                .flatMap { try? JSONDecoder().decode(PostSort.self, from: $0) } ?? .hot
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: postSortKey)
        }
    }

    static var commentSort: CommentSort {
        UserDefaults.standard.string(forKey: commentSortKey).flatMap(CommentSort.init(rawValue:)) ?? .hot
    }

    /// The sorts offered as a default: the plain ones and the common Top windows.
    static let offeredPostSorts: [PostSort] = PostSort.simpleCases
        + [TopWindow.day, .week, .month, .year, .all].map { PostSort.top($0) }
}

struct AppSettingsView: View {
    @AppStorage(AppPrefs.themeKey) private var theme = AppPrefs.Theme.system
    @AppStorage(AppPrefs.startFeedKey) private var startFeed = ListingType.all
    @AppStorage(AppPrefs.commentSortKey) private var commentSort = CommentSort.hot
    @AppStorage(AppSettingsKey.swipeActions) private var swipeActions = true
    @AppStorage(ExternalLinkPrefs.inAppBrowserKey) private var inAppBrowser = true
    @AppStorage(VideoHostPrefs.redGifsKey) private var redGifs = false
    @State private var postSort = AppPrefs.postSort

    var body: some View {
        List {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(AppPrefs.Theme.allCases) { Text($0.title).tag($0) }
                }
            }

            Section {
                Picker("Open on", selection: $startFeed) {
                    ForEach(ListingType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Sort posts by", selection: $postSort) {
                    ForEach(AppPrefs.offeredPostSorts, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Sort comments by", selection: $commentSort) {
                    ForEach(CommentSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Feeds")
            } footer: {
                Text("Where Home starts and how posts and comments are first sorted. You can still change them on each page. These stay on this device; your account's own defaults (in Content and account) are what the website uses.")
            }

            Section {
                Toggle("Open links in the app", isOn: $inAppBrowser)
            } header: {
                Text("Links")
            } footer: {
                Text("Web links open in a Safari view without leaving OpenLemmy. It keeps its own cookies and history, apart from Safari's. With Tor on, links always ask first and open in the browser, since neither uses Tor.")
            }

            Section {
                Toggle("Play RedGifs videos in the app", isOn: $redGifs)
            } header: {
                Text("Videos")
            } footer: {
                Text("Off: RedGifs posts show as links. On: tapping play asks api.redgifs.com for the video and downloads it from media.redgifs.com, so RedGifs sees your IP address unless Tor is on. No cookies are kept.")
            }

            Section {
                Toggle("Swipe actions", isOn: $swipeActions)
            } header: {
                Text("Gestures")
            } footer: {
                Text("Swipe a post right to vote, left to save or hide. Swipe a comment right to vote, left to reply or save. A long swipe does the first action.")
            }
        }
        .navigationTitle("App settings")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: postSort) { AppPrefs.postSort = postSort }
    }
}
