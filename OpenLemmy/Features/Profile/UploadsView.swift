import SwiftUI
import OpenLemmyKit

/// The pictures this account has on its instance, with a way to delete them.
struct UploadsView: View {
    @Environment(AppModel.self) private var app
    @State private var list: UploadList?
    @State private var profile: PersonProfile?
    @State private var loadError: String?
    @State private var opened: Upload?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 2)]

    var body: some View {
        ScrollView {
            if let list {
                if list.uploads.isEmpty {
                    ContentUnavailableView(
                        "No uploads", systemImage: "photo.on.rectangle",
                        description: Text("Pictures you add to posts or your profile are listed here."))
                } else {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(list.uploads) { upload in
                            Button { opened = upload } label: {
                                UploadTile(upload: upload, use: use(of: upload))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    VStack(spacing: 4) {
                        Text("^[\(list.uploads.count) upload](inflect: true)")
                        if !list.isComplete {
                            Text("There are more. Delete some and reload to see them.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load your uploads", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .overlay { if list == nil && loadError == nil { ProgressView() } }
        .navigationTitle("My uploads")
        .navigationBarTitleDisplayMode(.inline)
        .task { if list == nil { await load() } }
        .refreshable { await load() }
        .sheet(item: $opened) { upload in
            UploadDetailView(upload: upload, use: use(of: upload)) { try await delete(upload) }
        }
    }

    private func use(of upload: Upload) -> UploadUse? {
        if upload.isShown(by: profile?.person.avatarURL) { return .avatar }
        if upload.isShown(by: profile?.bannerURL) { return .banner }
        return upload.previewOfPost.map { .linkPreview(postTitle: $0) }
    }

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            // Only for the "Profile picture" marks, so the list does not depend on it.
            if let id = app.myPersonID { profile = (try? await client.personProfile(id: id)) ?? profile }
            list = try await client.allUploads()
        } catch {
            guard !Task.isCancelled else { return }
            list = nil
            loadError = error.localizedDescription
        }
    }

    private func delete(_ upload: Upload) async throws {
        guard let client = app.client else { return }
        do {
            try await client.deleteImage(upload.image)
        } catch {
            // The answer can get lost after the instance has done it, so look before complaining.
            guard let fresh = try? await client.allUploads(), fresh.isComplete else { throw error }
            list = fresh
            if fresh.uploads.contains(where: { $0.id == upload.id }) { throw error }
        }
        list?.uploads.removeAll { $0.id == upload.id }
    }
}

/// What the app knows about where an upload is shown. Posts and comments can't be looked up.
enum UploadUse: Hashable {
    case avatar, banner
    case linkPreview(postTitle: String)

    var title: LocalizedStringKey {
        switch self {
        case .avatar: "Profile picture"
        case .banner: "Banner"
        case .linkPreview: "Link preview"
        }
    }

    var symbol: String {
        switch self {
        case .avatar: "person.crop.circle.fill"
        case .banner: "person.text.rectangle.fill"
        case .linkPreview: "link"
        }
    }
}

private struct UploadTile: View {
    let upload: Upload
    let use: UploadUse?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                RemoteImage(url: upload.thumbnailURL, maxSize: 160) { phase in
                    switch phase {
                    case let .success(image): image.resizable().scaledToFill()
                    case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                    default: ProgressView()
                    }
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if let use {
                    Image(systemName: use.symbol)
                        .font(.caption)
                        .padding(5)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(5)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Uploaded \(upload.date, format: .dateTime.day().month(.wide).year())"))
            .accessibilityValue(use.map { Text($0.title) } ?? Text(verbatim: ""))
            .accessibilityAddTraits(.isButton)
    }
}

private struct UploadDetailView: View {
    let upload: Upload
    let use: UploadUse?
    let onDelete: () async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var isDeleting = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    RemoteImage(url: upload.image.url) { phase in
                        switch phase {
                        case let .success(image):
                            image.resizable().scaledToFit()
                        case .failure:
                            ContentUnavailableView("Can't show this file", systemImage: "photo")
                        default:
                            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 420)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Uploaded picture")
                }
                Section {
                    LabeledContent("Uploaded") {
                        Text(upload.date, format: .dateTime.day().month().year().hour().minute())
                    }
                    if let use {
                        LabeledContent("Used as") { Text(use.title) }
                    }
                    if case let .linkPreview(postTitle) = use, !postTitle.isEmpty {
                        LabeledContent("Post") { Text(verbatim: postTitle) }
                    }
                    ShareLink(item: upload.image.url) { Label("Share link", systemImage: "square.and.arrow.up") }
                }
                Section {
                    Button(role: .destructive) { confirming = true } label: {
                        HStack {
                            Label("Delete from the instance", systemImage: "trash")
                                .foregroundStyle(.red)
                            if isDeleting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isDeleting)
                    .confirmationDialog("Delete this picture for good?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { delete() }
                    } message: {
                        Text(warning)
                    }
                } footer: {
                    if let failure {
                        Text(failure).foregroundStyle(.red)
                    } else {
                        Text("Lemmy doesn't say which posts or comments show a picture. Wherever it is used, it will no longer load.")
                    }
                }
            }
            .navigationTitle("Upload")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(isDeleting)
                }
            }
            .interactiveDismissDisabled(isDeleting)
        }
    }

    private var warning: LocalizedStringKey {
        switch use {
        case .avatar: "This is your profile picture. It will stop showing until you choose a new one. This can't be undone."
        case .banner: "This is your banner. It will stop showing until you choose a new one. This can't be undone."
        case .linkPreview: "Your post stays, but it loses its preview picture. This can't be undone."
        case nil: "Posts and comments that use it will show a broken picture. Copies other people or instances have saved can remain. This can't be undone."
        }
    }

    private func delete() {
        failure = nil
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await onDelete()
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
