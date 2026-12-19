import SwiftUI
import OpenLemmyKit

/// Every image uploaded to the instance, to find and delete what must not stay.
struct InstanceMediaView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var model = PagedListModel<InstanceMedia> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var opened: InstanceMedia?
    @State private var deleting: InstanceMedia?
    @State private var error: String?

    var body: some View {
        List {
            ForEach(model.items) { media in
                Button { opened = media } label: { row(media) }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", systemImage: "trash") { deleting = media }.tint(.red)
                    }
                    .contextMenu {
                        Button("Open u/\(media.uploader.name)", systemImage: "person") { openRoute(.person(media.uploader)) }
                        Button("Delete…", systemImage: "trash", role: .destructive) { deleting = media }
                    }
                    .task { await model.loadMoreIfNeeded(current: media, using: app.client) }
            }
            PagedListFooter(model: model, emptyTitle: "No uploads", emptyImage: "photo.on.rectangle", emptyMessage: nil)
        }
        .listStyle(.plain)
        .navigationTitle("All media")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task {
            guard model.items.isEmpty else { return }
            model.loader = { client, cursor in try await client.allMedia(cursor: cursor) }
            await model.reload(using: app.client)
        }
        .sheet(item: $opened) { media in
            NavigationStack {
                RemoteImage(url: media.upload.image.url) { phase in
                    switch phase {
                    case let .success(image): image.resizable().scaledToFit()
                    case .failure: ContentUnavailableView("Can't show this file", systemImage: "photo")
                    default: ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(Text(verbatim: "u/\(media.uploader.name)"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { opened = nil } }
                        ToolbarItem(placement: .destructiveAction) {
                            Button("Delete", systemImage: "trash") { deleting = media }.tint(.red)
                        }
                    }
            }
        }
        .confirmationDialog("Delete this image for good?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { media in
            Button("Delete", role: .destructive) { delete(media) }
        } message: { _ in
            Text("Posts, comments and profiles that use it will show a broken picture. This can't be undone.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ media: InstanceMedia) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: media.upload.thumbnailURL, maxSize: 56) { phase in
                switch phase {
                case let .success(image): image.resizable().scaledToFill()
                case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                default: Color.secondary.opacity(0.15)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "u/\(media.uploader.fullName)").font(.subheadline).lineLimit(1)
                Text(media.upload.date, format: .dateTime.day().month().year().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                if let post = media.upload.previewOfPost {
                    Text(post.isEmpty ? String(localized: "Link preview") : String(localized: "Link preview for “\(post)”"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func delete(_ media: InstanceMedia) {
        guard let client = app.client else { return }
        opened = nil
        Task {
            do {
                try await client.deleteMedia(media)
                model.remove(media)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
