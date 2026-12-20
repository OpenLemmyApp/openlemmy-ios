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
    @AppStorage(AppSettingsKey.swipeActions) private var swipeActions = true
    @AppStorage(ExternalLinkPrefs.inAppBrowserKey) private var inAppBrowser = true
    @AppStorage(AppAccent.key) private var accentHex = ""
    @State private var appIcon = AppIconChoice.current

    private var accent: Binding<Color> {
        Binding(
            get: { AppAccent.uiColor(accentHex).map(Color.init(uiColor:)) ?? .white },
            set: { accentHex = AppAccent.hex($0) }
        )
    }

    var body: some View {
        List {
            Section {
                Picker("Theme", selection: $theme) {
                    ForEach(AppPrefs.Theme.allCases) { Text($0.title).tag($0) }
                }
                ColorPicker("Accent colour", selection: accent, supportsOpacity: false)
                if !accentHex.isEmpty {
                    Button("Use the default colour") { accentHex = "" }
                }
                NavigationLink {
                    AppIconPicker()
                } label: {
                    LabeledContent {
                        Image(appIcon.preview)
                            .resizable()
                            .frame(width: 30, height: 30)
                    } label: {
                        Text("App icon")
                    }
                }
                .onAppear { appIcon = AppIconChoice.current }
            } header: {
                Text("Appearance")
            } footer: {
                Text("Buttons, links and highlights use the accent colour. By default it is white, or black in light mode, like the tab bar.")
            }

            Section {
                Toggle("Open links in the app", isOn: $inAppBrowser)
            } header: {
                Text("Links")
            } footer: {
                Text("Web links open in a Safari view without leaving OpenLemmy. It keeps its own cookies and history, apart from Safari's. With Tor on, links always ask first and open in the browser, since neither uses Tor.")
            }

            Section {
                Toggle("Swipe actions", isOn: $swipeActions)
            } header: {
                Text("Gestures")
            } footer: {
                Text("Swipe a post right to vote, left to save or hide. Swipe a comment right to vote, left to reply or save. A long swipe does the first action.")
            }
        }
        .navigationTitle("App")
        .navigationBarTitleDisplayMode(.inline)
    }
}
