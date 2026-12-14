import SwiftUI
import OpenLemmyKit

/// What moderators and admins did, for one community or the whole instance. Lemmy keeps
/// this public so moderation can be checked.
struct ModlogView: View {
    let community: Community?

    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var filter: ModlogFilter = .all
    @State private var model = PagedListModel<ModlogEntry> { _, _ in Page(items: [], nextCursor: nil) }

    var body: some View {
        List {
            controls
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            ForEach(model.items) { entry in
                Button { open(entry) } label: { ModlogRow(entry: entry, showsCommunity: community == nil) }
                    .buttonStyle(.plain)
                    .task { await model.loadMoreIfNeeded(current: entry, using: app.client) }
            }

            PagedListFooter(model: model, emptyTitle: "Nothing logged", emptyImage: "list.bullet.rectangle")
        }
        .listStyle(.plain)
        .navigationTitle(community.map { "Modlog: c/\($0.name)" } ?? String(localized: "Moderation log"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task(id: filter) {
            let query = ModlogQuery(communityID: community?.id, filter: filter)
            model.loader = { client, cursor in
                var page = query
                page.cursor = cursor
                return try await client.modlog(page)
            }
            await model.reload(using: app.client)
        }
    }

    private var controls: some View {
        HStack {
            Menu {
                Picker("Show", selection: $filter) {
                    ForEach(ModlogFilter.allCases, id: \.self) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
            } label: {
                MenuChip(title: filter.title, systemImage: "line.3.horizontal.decrease")
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func open(_ entry: ModlogEntry) {
        // Purged things are gone; removed ones still open, for moderators and the author.
        switch entry.action {
        case .purgePost, .purgeComment, .purgePerson, .purgeCommunity: return
        default: break
        }
        if let postID = entry.postID {
            openRoute(.postID(postID))
        } else if let person = entry.person {
            openRoute(.person(person))
        } else if let community = entry.community {
            openRoute(.community(community))
        }
    }
}

private struct ModlogRow: View {
    let entry: ModlogEntry
    let showsCommunity: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(entry.isRevert ? Color.green : entry.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.headline).font(.subheadline.weight(.semibold))
                if let target {
                    Text(target).font(.subheadline).lineLimit(3)
                }
                if let reason = entry.reason {
                    Text("Reason: \(reason)").font(.caption).foregroundStyle(.secondary).lineLimit(4)
                }
                Text(byline).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The post, comment, person, community or instance the action was about.
    private var target: String? {
        // A comment action names its post too; the comment is what it was about.
        if let text = entry.commentText?.markdownPreview, !text.isEmpty { return "“\(text)”" }
        if let title = entry.postTitle { return title }
        if let person = entry.person { return "u/\(person.fullName)" }
        if let community = entry.community, !showsCommunity { return "c/\(community.fullName)" }
        if let domain = entry.instanceDomain { return domain }
        return nil
    }

    private var byline: String {
        var parts: [String] = []
        if showsCommunity, let community = entry.community { parts.append("c/\(community.fullName)") }
        if let mod = entry.moderator { parts.append(String(localized: "by \(mod.name)")) }
        parts.append(entry.published.shortAge)
        if let expires = entry.expires, !entry.isRevert {
            parts.append(expires > .now
                ? String(localized: "ends \(expires.formatted(date: .abbreviated, time: .omitted))")
                : String(localized: "ended"))
        }
        return parts.joined(separator: " · ")
    }
}

extension ModlogFilter {
    var title: String {
        switch self {
        case .all: String(localized: "Everything")
        case .removedPosts: String(localized: "Removed posts")
        case .removedComments: String(localized: "Removed comments")
        case .bans: String(localized: "Instance bans")
        case .communityBans: String(localized: "Community bans")
        case .moderators: String(localized: "Moderator changes")
        case .locks: String(localized: "Locked posts")
        case .features: String(localized: "Pinned posts")
        case .purges: String(localized: "Purged posts")
        }
    }
}

extension ModlogEntry {
    var headline: String {
        let undo = isRevert
        switch action {
        case .removePost: return undo ? String(localized: "Restored a post") : String(localized: "Removed a post")
        case .lockPost: return undo ? String(localized: "Unlocked a post") : String(localized: "Locked a post")
        case .featurePost: return undo ? String(localized: "Unpinned a post") : String(localized: "Pinned a post")
        case .removeComment: return undo ? String(localized: "Restored a comment") : String(localized: "Removed a comment")
        case .lockComment: return undo ? String(localized: "Unlocked a comment") : String(localized: "Locked a comment")
        case .removeCommunity: return undo ? String(localized: "Restored a community") : String(localized: "Removed a community")
        case .hideCommunity: return undo ? String(localized: "Unhid a community") : String(localized: "Hid a community from All")
        case .changeCommunityVisibility: return String(localized: "Changed who can see a community")
        case .banFromCommunity: return undo ? String(localized: "Unbanned from a community") : String(localized: "Banned from a community")
        case .addModerator: return undo ? String(localized: "Removed a moderator") : String(localized: "Added a moderator")
        case .transferCommunity: return String(localized: "Handed over a community")
        case .ban: return undo ? String(localized: "Unbanned from the instance") : String(localized: "Banned from the instance")
        case .addAdmin: return undo ? String(localized: "Removed an admin") : String(localized: "Added an admin")
        case .purgePerson: return String(localized: "Purged a person")
        case .purgeCommunity: return String(localized: "Purged a community")
        case .purgePost: return String(localized: "Purged a post")
        case .purgeComment: return String(localized: "Purged a comment")
        case .blockInstance: return undo ? String(localized: "Unblocked an instance") : String(localized: "Blocked an instance")
        case .allowInstance: return undo ? String(localized: "Took an instance off the allow list") : String(localized: "Allowed an instance")
        case .warnPost: return String(localized: "Warned about a post")
        case .warnComment: return String(localized: "Warned about a comment")
        case .other: return String(localized: "Moderator action")
        }
    }

    var systemImage: String {
        switch action {
        case .removePost, .removeComment, .removeCommunity: "trash"
        case .lockPost, .lockComment: isRevert ? "lock.open" : "lock"
        case .featurePost: isRevert ? "pin.slash" : "pin"
        case .hideCommunity, .changeCommunityVisibility: "eye.slash"
        case .banFromCommunity, .ban: "person.crop.circle.badge.xmark"
        case .addModerator, .addAdmin, .transferCommunity: "shield.lefthalf.filled"
        case .purgePerson, .purgeCommunity, .purgePost, .purgeComment: "flame"
        case .blockInstance, .allowInstance: "server.rack"
        case .warnPost, .warnComment: "exclamationmark.bubble"
        case .other: "list.bullet.rectangle"
        }
    }

    var tint: Color {
        switch action {
        case .removePost, .removeComment, .removeCommunity, .ban, .banFromCommunity,
             .purgePerson, .purgeCommunity, .purgePost, .purgeComment, .blockInstance: .red
        case .lockPost, .lockComment, .warnPost, .warnComment, .hideCommunity: .orange
        default: .accentColor
        }
    }
}
