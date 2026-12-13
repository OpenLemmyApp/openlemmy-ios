import SwiftUI
import OpenLemmyKit

/// Someone else's profile, opened from a post or comment.
struct PersonProfileView: View {
    let person: Person
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProfileView(personID: person.id, isMe: person.id == app.me?.person.id) {
            HStack {
                GlassIconButton("Back", systemImage: "chevron.left") { dismiss() }
                Spacer()
                if let link = person.actorID {
                    ShareLink(item: link) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .glassBackground(in: Circle())
                    .tint(.primary)
                    .accessibilityLabel("Share profile")
                }
            }
        }
    }
}
