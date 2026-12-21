import SwiftUI
import OpenLemmyKit

/// Icon, title and `name@host` of a community, with its member count when known.
struct CommunityRow: View {
    let community: Community
    var iconSize: CGFloat = 32

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(url: community.iconURL, name: community.name, size: iconSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(community.title).foregroundStyle(.primary).lineLimit(1)
                HStack(spacing: 4) {
                    Text(community.fullName)
                    if let subscribers = community.subscribers {
                        Text(subscribers.compactLabel(one: "· 1 member") { "· \($0) members" })
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            if community.isNSFW {
                Spacer()
                Text("NSFW").font(.caption2.bold()).foregroundStyle(.red)
            }
        }
    }
}
