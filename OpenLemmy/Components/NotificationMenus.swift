import SwiftUI
import OpenLemmyKit

extension PostNotifications {
    var title: String {
        switch self {
        case .allComments: String(localized: "All comments")
        case .repliesAndMentions: String(localized: "Replies and mentions")
        case .mute: String(localized: "None")
        }
    }
}

extension CommunityNotifications {
    var title: String {
        switch self {
        case .allPostsAndComments: String(localized: "All posts and comments")
        case .allPosts: String(localized: "All posts")
        case .repliesAndMentions: String(localized: "Replies and mentions")
        case .mute: String(localized: "None")
        }
    }
}

/// A submenu that picks what reaches your inbox.
struct NotificationsMenu<Mode: Hashable>: View {
    let modes: [Mode]
    let current: Mode
    let title: (Mode) -> String
    /// Choosing one of the fuller modes also joins the community.
    let joins: Bool
    let onPick: (Mode) -> Void

    var body: some View {
        Menu {
            // Toggles and not a Picker: a menu drops the section's title when it holds a Picker.
            Section {
                ForEach(modes, id: \.self) { mode in
                    Toggle(title(mode), isOn: Binding(get: { mode == current }, set: { if $0 { onPick(mode) } }))
                }
            } header: {
                if joins { Text("“All” also joins the community") }
            }
        } label: {
            Label("Notifications", systemImage: "bell")
        }
    }
}
