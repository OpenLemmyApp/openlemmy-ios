import SwiftUI
import UIKit
import OpenLemmyKit

/// The "…" on every post card: save, share and copy, and report or block.
struct PostMenu: View {
    let post: Post
    var onSave: (() -> Void)?
    /// Edit and delete, on your own posts.
    var offersOwnerActions = true
    /// In a top bar the dots match the bright back button beside them.
    var inTopBar = false

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.presentRowSheet) private var presentRowSheet
    @State private var editing: Post?
    @State private var isConfirmingDelete = false
    @State private var isDeleting = false
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false
    @State private var reporting: ReportTarget?
    @State private var removing: RemovalTarget?
    @State private var banning: BanTarget?
    @State private var moderatorSheet: RowSheet?
    @State private var blocking: BlockTarget?
    @State private var error: String?

    private var isMine: Bool { app.isMe(post.creator) }

    /// Saving a video can take a while; the notice says when it is done.
    private func save(_ work: @escaping () async throws -> Void) {
        home.notice = String(localized: "Saving…")
        Task {
            do {
                try await work()
                home.notice = String(localized: "Saved to Photos")
            } catch {
                home.notice = (error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't save")
            }
        }
    }

    var body: some View {
        Menu {
            if let onSave {
                Button(post.isSaved ? "Unsave" : "Save", systemImage: post.isSaved ? "bookmark.slash" : "bookmark", action: onSave)
            }
            if let link = post.apID {
                Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
                ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
            }
            switch post.media {
            case let .image(url):
                Button("Save to Photos", systemImage: "arrow.down.to.line") { save { try await MediaSaver.saveImage(from: url) } }
            case let .video(url):
                Button("Save to Photos", systemImage: "arrow.down.to.line") { save { try await MediaSaver.saveVideo(from: url) } }
            default:
                EmptyView()
            }
            Button("Copy text", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = [post.title, post.body].compactMap { $0 }.joined(separator: "\n\n")
            }
            if app.activeAccount?.isGuest == false {
                Divider()
                Button(post.isRead ? "Mark as unread" : "Mark as read",
                       systemImage: post.isRead ? "envelope.badge" : "envelope.open") {
                    update { client in
                        try await client.markRead(postIDs: [post.id], !post.isRead)
                        var changed = post
                        changed.isRead.toggle()
                        return changed
                    }
                }
                Button(post.isHidden ? "Unhide" : "Hide", systemImage: post.isHidden ? "eye" : "eye.slash") {
                    update { client in
                        try await client.hide(postID: post.id, !post.isHidden)
                        var changed = post
                        changed.isHidden.toggle()
                        return changed
                    }
                }
                if app.client?.hasNotificationSettings == true {
                    NotificationsMenu(
                        modes: PostNotifications.allCases, current: post.notifications, title: \.title,
                        joins: !post.community.isLocal && post.subscription == .notSubscribed
                    ) { mode in
                        update { client in
                            try await client.setNotifications(mode, postID: post.id)
                            if mode.joinsRemoteCommunity { app.joinedForNotifications(post.community) }
                            var changed = post
                            changed.notifications = mode
                            return changed
                        }
                    }
                }
            }
            if isMine, offersOwnerActions, !post.isDeleted {
                Divider()
                Button("Edit post", systemImage: "pencil") { show(.editPost(post)) }
                Button("Delete post", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
            if app.canModerate(post.community) {
                Divider()
                moderatorMenu
            }
            if !isMine {
                Divider()
                Button("Report", systemImage: "flag", role: .destructive) {
                    if app.requireSignIn() { show(.report(.post(post))) }
                }
                Button("Block u/\(post.creator.name)", systemImage: "person.slash", role: .destructive) {
                    if app.requireSignIn() { blocking = .person(post.creator) }
                }
                Button("Block c/\(post.community.name)", systemImage: "nosign", role: .destructive) {
                    if app.requireSignIn() { blocking = .community(post.community) }
                }
                if let instance = app.blockableInstance(id: post.community.instanceID, host: post.community.host) {
                    Button("Block \(instance.host)", systemImage: "server.rack", role: .destructive) {
                        if app.requireSignIn() { blocking = .instance(instance) }
                    }
                }
            }
        } label: {
            Group {
                if isDeleting {
                    // Erasing takes two requests; show that something is happening.
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(inTopBar ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                }
            }
            .frame(width: 36, height: 30)
            .contentShape(Rectangle())
        }
        .disabled(isDeleting)
        .buttonStyle(.borderless)
        .tint(inTopBar ? .primary : .secondary)
        .accessibilityLabel("More actions")
        // Asked from the button, so on iOS 26 the question opens beside it.
        .confirmationDialog("Delete this post?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            DeleteChoices.buttons(alwaysErase: alwaysErase) { delete(erase: $0) }
        } message: {
            DeleteChoices.message(alwaysErase: alwaysErase)
        }
        .sheet(item: $editing) { post in
            PostComposer(editing: post) { saved in home.postChanged(saved) }
        }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .sheet(item: $removing) { RemoveSheet(target: $0) }
        .sheet(item: $banning) { BanSheet(target: $0) }
        .sheet(item: $moderatorSheet) { sheet in
            switch sheet {
            case let .votes(target): VotesSheet(target: target)
            case let .warn(target): WarnSheet(target: target)
            case let .moderatorEdit(post): ModeratorEditSheet(post: post)
            case .instanceBan, .purgePost, .purgeComment: AdminRowSheet(sheet: sheet)
            default: EmptyView()
            }
        }
        .blockConfirmation($blocking, app: app) { error = $0 }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var moderatorMenu: some View {
        Menu {
            if !post.isDeleted {
                Button(post.isLocked ? "Unlock comments" : "Lock comments", systemImage: post.isLocked ? "lock.open" : "lock") {
                    update { try await $0.lock(postID: post.id, !post.isLocked) }
                }
                Button(post.isFeaturedInCommunity ? "Unpin from community" : "Pin in community",
                       systemImage: post.isFeaturedInCommunity ? "pin.slash" : "pin") {
                    update { try await $0.pin(postID: post.id, !post.isFeaturedInCommunity, in: .community) }
                }
                if app.me?.isAdmin == true {
                    Button(post.isFeaturedOnInstance ? "Unpin from front page" : "Pin on front page",
                           systemImage: post.isFeaturedOnInstance ? "pin.slash" : "pin.circle") {
                        update { try await $0.pin(postID: post.id, !post.isFeaturedOnInstance, in: .instance) }
                    }
                }
            }
            Button("See votes", systemImage: "arrow.up.arrow.down") { show(.votes(.post(post))) }
            if app.client?.hasLemmy1Moderation == true, !post.isDeleted {
                Button("Edit tags and NSFW…", systemImage: "tag") { show(.moderatorEdit(post)) }
                if !isMine {
                    Button("Warn author…", systemImage: "exclamationmark.bubble") { show(.warn(.post(post))) }
                }
            }
            // Your own posts you delete instead.
            if !isMine || post.isRemoved {
                Button(post.isRemoved ? "Restore post…" : "Remove post…",
                       systemImage: post.isRemoved ? "arrow.uturn.backward" : "trash",
                       role: post.isRemoved ? nil : .destructive) { show(.remove(.post(post))) }
            }
            if !isMine {
                BanButton(person: post.creator, community: post.community) { show(.ban($0)) }
            }
            if app.isAdmin {
                Divider()
                if !isMine {
                    Button("Ban from instance…", systemImage: "person.fill.xmark", role: .destructive) {
                        show(.instanceBan(InstanceBanTarget(person: post.creator)))
                    }
                }
                Button("Purge post…", systemImage: "trash.slash", role: .destructive) { show(.purgePost(post)) }
            }
        } label: {
            Label("Moderate", systemImage: "shield")
        }
    }

    /// From the list when it offers that (see `rowSheets()`), else from here.
    private func show(_ sheet: RowSheet) {
        if let presentRowSheet { return presentRowSheet(sheet) }
        switch sheet {
        case let .editPost(post): editing = post
        case let .report(target): reporting = target
        case let .remove(target): removing = target
        case let .ban(target): banning = target
        case .votes, .warn, .moderatorEdit, .instanceBan, .purgePost, .purgeComment: moderatorSheet = sheet
        }
    }

    /// Runs a change on the server, then tells every list showing the post.
    private func update(_ change: @escaping (any LemmyClient) async throws -> Post) {
        Task {
            do {
                guard let client = app.client else { return }
                home.postChanged(try await change(client))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func delete(erase: Bool) {
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                guard let client = app.client else { return }
                let deleted = erase ? try await client.erasePost(post) : try await client.deletePost(id: post.id, true)
                // Every list showing the post drops it.
                home.postChanged(deleted)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
