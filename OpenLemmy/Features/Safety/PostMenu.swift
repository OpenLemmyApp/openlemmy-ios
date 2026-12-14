import SwiftUI
import UIKit
import OpenLemmyKit

/// The "…" on every post card: save, share and copy, and report or block.
struct PostMenu: View {
    let post: Post
    var onSave: (() -> Void)?
    /// Edit and delete, on your own posts.
    var offersOwnerActions = true

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var editing: Post?
    @State private var isConfirmingDelete = false
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false
    @State private var reporting: ReportTarget?
    @State private var blocking: BlockTarget?
    @State private var error: String?

    private var isMine: Bool { app.isMe(post.creator) }

    var body: some View {
        Menu {
            if let onSave {
                Button(post.isSaved ? "Unsave" : "Save", systemImage: post.isSaved ? "bookmark.slash" : "bookmark", action: onSave)
            }
            if let link = post.apID {
                Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
                ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
            }
            Button("Copy text", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = [post.title, post.body].compactMap { $0 }.joined(separator: "\n\n")
            }
            if isMine, offersOwnerActions, !post.isDeleted {
                Divider()
                Button("Edit post", systemImage: "pencil") { editing = post }
                Button("Delete post", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
            if !isMine {
                Divider()
                Button("Report", systemImage: "flag", role: .destructive) {
                    if app.requireSignIn() { reporting = .post(post) }
                }
                Button("Block u/\(post.creator.name)", systemImage: "person.slash", role: .destructive) {
                    if app.requireSignIn() { blocking = .person(post.creator) }
                }
                Button("Block c/\(post.community.name)", systemImage: "nosign", role: .destructive) {
                    if app.requireSignIn() { blocking = .community(post.community) }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(.secondary)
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
        .blockConfirmation($blocking, app: app) { error = $0 }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func delete(erase: Bool) {
        Task {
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
