import SwiftUI
import PhotosUI
import OpenLemmyKit

/// The instance's own emojis, which people pick in the editor or type as `:shortcode:`.
struct CustomEmojisView: View {
    @Environment(AppModel.self) private var app
    @State private var emojis: [CustomEmoji] = []
    @State private var isLoading = true
    @State private var editing: EmojiEdit?
    @State private var deleting: CustomEmoji?
    @State private var error: String?

    private var categories: [(String, [CustomEmoji])] {
        Dictionary(grouping: emojis, by: \.category)
            .map { ($0.key, $0.value.sorted { $0.shortcode < $1.shortcode }) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    var body: some View {
        List {
            ForEach(categories, id: \.0) { category, list in
                Section {
                    ForEach(list) { emoji in
                        Button { editing = EmojiEdit(emoji: emoji) } label: { row(emoji) }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = emoji }
                            }
                            .contextMenu {
                                Button("Edit…", systemImage: "pencil") { editing = EmojiEdit(emoji: emoji) }
                                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = emoji }
                            }
                    }
                } header: {
                    Text(verbatim: category.isEmpty ? String(localized: "No category") : category)
                }
            }
        }
        .overlay {
            if isLoading && emojis.isEmpty {
                ProgressView()
            } else if emojis.isEmpty {
                ContentUnavailableView("No custom emojis", systemImage: "face.smiling",
                                       description: Text("Emojis you add here can be used by everybody on the instance."))
            }
        }
        .navigationTitle("Custom emojis")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Add emoji", systemImage: "plus") { editing = EmojiEdit(emoji: nil) }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $editing) { edit in
            EmojiSheet(emoji: edit.emoji, categories: Set(emojis.map(\.category)).sorted()) { Task { await load() } }
        }
        .confirmationDialog("Delete this emoji?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { emoji in
            Button("Delete :\(emoji.shortcode):", role: .destructive) { delete(emoji) }
        } message: { _ in
            Text("Posts and comments that use it show its text instead of the picture.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ emoji: CustomEmoji) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: emoji.imageURL, maxSize: 64) { phase in
                if let image = phase.image { image.resizable().scaledToFit() } else { Color.secondary.opacity(0.15) }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: ":\(emoji.shortcode):").foregroundStyle(Color.primary)
                Text(emoji.altText).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
            }
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            emojis = try await client.customEmojis()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ emoji: CustomEmoji) {
        guard let client = app.client else { return }
        Task {
            do {
                try await client.deleteEmoji(id: emoji.id)
                emojis.removeAll { $0.id == emoji.id }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct EmojiEdit: Identifiable {
    let emoji: CustomEmoji?
    let id = UUID()
}

private struct EmojiSheet: View {
    let emoji: CustomEmoji?
    let categories: [String]
    let onDone: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var shortcode = ""
    @State private var altText = ""
    @State private var category = ""
    @State private var keywords = ""
    @State private var imageURL: URL?
    /// Uploaded in this sheet and not used yet; deleted again if the sheet is cancelled.
    @State private var pendingUpload: UploadedImage?
    @State private var photo: PhotosPickerItem?
    @State private var isUploading = false
    @State private var isSending = false
    @State private var error: String?
    @State private var didLoad = false

    private var cleanShortcode: String { CustomEmojiDraft.cleanShortcode(shortcode) }
    /// Lemmy 0.19 can't rename an emoji.
    private var canRename: Bool { emoji == nil || app.client?.apiVersion == .v4 }
    private var canSave: Bool {
        !cleanShortcode.isEmpty && imageURL != nil && !altText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isUploading
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Group {
                            if let imageURL {
                                RemoteImage(url: imageURL) { phase in
                                    if let image = phase.image { image.resizable().scaledToFit() } else { Color.secondary.opacity(0.15) }
                                }
                            } else {
                                Color.secondary.opacity(0.15).overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("Picture")
                        Spacer()
                        if isUploading {
                            ProgressView()
                        } else {
                            PhotosPicker(selection: $photo, matching: .images) {
                                Text(imageURL == nil ? "Choose" : "Change")
                            }
                        }
                    }
                } footer: {
                    Text("A small square picture works best. Animated pictures keep only their first frame.")
                }
                Section {
                    if canRename {
                        TextField("Shortcode", text: $shortcode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        LabeledContent("Shortcode") { Text(verbatim: ":\(cleanShortcode):") }
                    }
                } footer: {
                    if canRename {
                        Text(cleanShortcode.isEmpty
                             ? String(localized: "Small letters, digits and underscores.")
                             : String(localized: "People type :\(cleanShortcode): to use it."))
                    }
                }
                Section {
                    TextField("Description", text: $altText)
                } footer: {
                    Text("Read out by screen readers, and shown where pictures can't load.")
                }
                Section {
                    TextField("Category", text: $category)
                    if !categories.isEmpty {
                        Menu("Pick an existing category") {
                            ForEach(categories.filter { !$0.isEmpty }, id: \.self) { name in
                                Button(name) { category = name }
                            }
                        }
                    }
                } footer: {
                    Text("Emojis are grouped by category in the picker.")
                }
                Section {
                    TextField("Keywords, separated by commas", text: $keywords)
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text("Help people find it when they search.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(emoji == nil ? "New emoji" : "Edit emoji")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancel() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(emoji == nil ? "Add" : "Save") { send() }.disabled(!canSave)
                    }
                }
            }
            .interactiveDismissDisabled(isSending || isUploading || pendingUpload != nil)
            .onChange(of: photo) { _, item in if let item { Task { await upload(item) } } }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            if let emoji {
                shortcode = emoji.shortcode
                altText = emoji.altText
                category = emoji.category
                keywords = emoji.keywords.joined(separator: ", ")
                imageURL = emoji.imageURL
            }
        }
    }

    private func cancel() {
        discardPendingUpload()
        dismiss()
    }

    /// A picture uploaded here but not saved with the emoji would stay on the server unused.
    private func discardPendingUpload() {
        guard let pendingUpload, let client = app.client else { return }
        self.pendingUpload = nil
        Task { try? await client.deleteImage(pendingUpload) }
    }

    private func upload(_ item: PhotosPickerItem) async {
        guard let client = app.client else { return }
        isUploading = true
        error = nil
        defer {
            isUploading = false
            photo = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ImagePreparation.Failure.unreadable }
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparation.prepare(data, maxPixelSize: 256)
            }.value
            let uploaded = try await client.uploadImage(prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
            discardPendingUpload()
            pendingUpload = uploaded
            imageURL = uploaded.url
        } catch is ImagePreparation.Failure {
            error = String(localized: "This image could not be read. Try another one.")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() {
        guard let client = app.client, let imageURL else { return }
        isSending = true
        error = nil
        let draft = CustomEmojiDraft(
            shortcode: shortcode, imageURL: imageURL, altText: altText, category: category,
            keywords: keywords.split(separator: ",").map(String.init))
        Task {
            defer { isSending = false }
            do {
                if let emoji {
                    _ = try await client.editEmoji(id: emoji.id, draft)
                } else {
                    _ = try await client.createEmoji(draft)
                }
                pendingUpload = nil
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
