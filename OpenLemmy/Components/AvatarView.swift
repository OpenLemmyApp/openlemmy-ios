import SwiftUI
import OpenLemmyKit

/// A round avatar or community icon, with initials when there is no picture.
struct AvatarView: View {
    let url: URL?
    let name: String
    var size: CGFloat = 24

    var body: some View {
        RemoteImage(url: url, maxSize: size) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(tint.gradient)
            Text(name.prefix(1).uppercased())
                .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private var tint: Color { Self.tint(for: name) }

    /// A stable colour per name so the same community always looks the same.
    static func tint(for name: String) -> Color {
        let palette: [Color] = [.blue, .indigo, .teal, .cyan, .mint, .purple, .orange, .pink]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[hash % palette.count]
    }
}

/// Somebody's profile picture, or their initial when the account hides profile pictures.
/// Your own always shows.
struct PersonAvatarView: View {
    let person: Person
    var size: CGFloat = 24

    @Environment(AppModel.self) private var app

    var body: some View {
        AvatarView(
            url: app.display.showAvatars || app.isMe(person) ? person.avatarURL : nil,
            name: person.name, size: size)
    }
}
