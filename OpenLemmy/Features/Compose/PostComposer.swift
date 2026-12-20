import PhotosUI
import SwiftUI
import OpenLemmyKit

/// Create a new post, or edit one of your own.
struct PostComposer: View {
    let editing: Post?
    let onDone: (Post) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var community: Community?
    @State private var title: String
    @State private var link: String
    @State private var bodyText: String
    @State private var isNSFW: Bool
    @State private var altText: String
    /// The community's post tags (Lemmy 1.0 and later); nil until they have loaded.
    @State private var availableTags: [PostTag]?
    @State private var chosenTags: Set<Int>

    @State private var photo: PhotosPickerItem?
    @State private var uploaded: UploadedImage?
    @State private var uploadTask: Task<Void, Never>?
    @State private var didPost = false
    @State private var isUploading = false
    @State private var isSending = false
    @State private var error: String?
    @State private var isConfirmingDiscard = false
    /// The fields came back from a draft; shown at the top.
    @State private var restoredDraft = false
    /// Thrown away: the draft must not be written again on the way out.
    @State private var isFinished = false
    @FocusState private var isBodyFocused: Bool
    /// What the linked page says about itself, fetched by the instance (not the phone).
    @State private var preview: LinkMetadata?
    @State private var previewFor: URL?
    @State private var isFetchingPreview = false

    init(community: Community? = nil, editing: Post? = nil, onDone: @escaping (Post) -> Void) {
        self.editing = editing
        self.onDone = onDone
        _community = State(initialValue: editing?.community ?? community)
        _title = State(initialValue: editing?.title ?? "")
        _link = State(initialValue: editing?.url?.absoluteString ?? "")
        _bodyText = State(initialValue: editing?.body ?? "")
        _isNSFW = State(initialValue: editing?.isNSFW ?? community?.isNSFW ?? false)
        _altText = State(initialValue: editing?.altText ?? "")
        _chosenTags = State(initialValue: Set(editing?.tags.map(\.id) ?? []))
    }

    // MARK: Validation

    private var trimmedLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Tracking parameters come off before posting, when that privacy setting is on.
    private var parsedLink: URL? { PostDraft.parseLink(trimmedLink).map(PrivacyPrefs.cleaned) }
    private var linkIsInvalid: Bool { !trimmedLink.isEmpty && parsedLink == nil }

    private var draft: PostDraft? {
        guard let community, !linkIsInvalid else { return nil }
        let draft = PostDraft(
            communityID: community.id, title: title, url: parsedLink,
            body: bodyText, isNSFW: isNSFW, altText: altText, tagIDs: tagIDsToSend
        )
        return draft.problem == nil ? draft : nil
    }

    /// Nothing is sent unless the tags loaded and, when editing, were changed: a failed load
    /// must not take the post's tags off.
    private var tagIDsToSend: [Int]? {
        guard let availableTags, !availableTags.isEmpty || editing != nil else { return nil }
        let ids = availableTags.ids(in: chosenTags)
        if let editing, Set(ids) == Set(editing.tags.map(\.id)) { return nil }
        return ids
    }

    private var tagsChanged: Bool { editing != nil && tagIDsToSend != nil }

    private var hasChanges: Bool {
        if let editing {
            return title != editing.title || trimmedLink != (editing.url?.absoluteString ?? "")
                || bodyText != (editing.body ?? "") || isNSFW != editing.isNSFW
                || altText != (editing.altText ?? "") || tagsChanged
        }
        return !title.isEmpty || !trimmedLink.isEmpty || !bodyText.isEmpty
    }

    private var canSend: Bool { draft != nil && hasChanges && !isSending && !isUploading }

    private var titleCount: Int { title.trimmingCharacters(in: .whitespacesAndNewlines).count }

    // MARK: Views

    var body: some View {
        NavigationStack {
            Form {
                if restoredDraft {
                    Section {
                        DraftRestoredNote { startOver() }
                    }
                }
                communitySection
                titleSection
                linkSection
                Section {
                    MarkdownEditor(text: $bodyText, placeholder: "Body (optional). Markdown works.", isFocused: $isBodyFocused)
                }
                if let availableTags, !availableTags.isEmpty {
                    Section {
                        TagChoiceRows(tags: availableTags, chosen: $chosenTags)
                    } header: {
                        Text("Tags")
                    } footer: {
                        Text("Optional. Tags help people find and filter posts in this community.")
                    }
                }
                Section {
                    Toggle("NSFW", isOn: $isNSFW)
                } footer: {
                    Text("Mark posts with adult or disturbing content. They will be blurred for others.")
                }
            }
            .navigationTitle(editing == nil ? "New post" : "Edit post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog(
                        editing == nil ? "Keep this as a draft?" : "Discard your changes?",
                        isPresented: $isConfirmingDiscard, titleVisibility: .visible
                    ) {
                        if editing == nil {
                            Button("Save draft") { dismiss() }
                        }
                        Button("Discard", role: .destructive) {
                            isFinished = true
                            removeDraft()
                            dismiss()
                        }
                        Button("Keep editing", role: .cancel) {}
                    } message: {
                        if editing == nil {
                            Text("Drafts stay on this phone. Start a new post to pick it up again, or find it under Settings → Drafts.")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(editing == nil ? "Post" : "Save") { Task { await send() } }
                            .disabled(!canSend)
                    }
                }
            }
            // A new post is kept as a draft when the sheet is swiped away; an edit would be lost.
            .interactiveDismissDisabled(editing != nil && hasChanges)
            .alert(
                "Something went wrong",
                isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                actions: { Button("OK") { error = nil } },
                message: { Text(error ?? "") }
            )
            .onChange(of: photo) { _, item in
                guard let item else { return }
                uploadTask = Task { await upload(item) }
            }
            .task(id: uploaded == nil ? parsedLink : nil) { [parsedLink] in await fetchPreview(of: parsedLink) }
            .task(id: community?.id) { await loadTags() }
            .task(id: draftFields) {
                // Kept while typing, so a crash or a closed app loses at most a second.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                saveDraft()
            }
        }
        // On the sheet's root, not the form: pushing the community picker must not count.
        .onAppear { restoreDraft() }
        .onDisappear {
            uploadTask?.cancel()
            saveDraft()
            // A picture kept with a draft stays on the instance until the draft is posted or thrown away.
            if !didPost, !keepsDraft, let uploaded { Self.discard(uploaded, using: app.client) }
        }
    }

    // MARK: Drafts

    private var accountID: String? { app.activeAccount.flatMap { $0.isGuest ? nil : $0.id } }

    private var currentDraft: SavedDraft? {
        guard editing == nil, let accountID else { return nil }
        return SavedDraft(
            accountID: accountID, target: .post, context: community?.title ?? "",
            title: title, link: link, body: bodyText, isNSFW: isNSFW, altText: altText,
            communityID: community?.id, image: uploaded.map(SavedDraft.Image.init)
        )
    }

    /// What a draft holds, to notice changes (the date would differ on every look).
    private var draftFields: [String] {
        [title, link, bodyText, altText, String(isNSFW), String(community?.id ?? 0), uploaded?.filename ?? ""]
    }

    private var keepsDraft: Bool { !isFinished && currentDraft.map { !$0.isEmpty } == true }

    private func saveDraft() {
        guard !isFinished, !didPost, let currentDraft else { return }
        app.drafts.save(currentDraft)
    }

    private func removeDraft() {
        guard let accountID else { return }
        app.drafts.remove(accountID: accountID, target: .post)
    }

    private func restoreDraft() {
        guard editing == nil, title.isEmpty, link.isEmpty, bodyText.isEmpty, uploaded == nil,
              let accountID, let draft = app.drafts.draft(accountID: accountID, target: .post) else { return }
        title = draft.title
        link = draft.link
        bodyText = draft.body
        isNSFW = draft.isNSFW
        altText = draft.altText
        uploaded = draft.image?.uploaded
        restoredDraft = true
        // The community the composer was opened in wins over the draft's.
        if community == nil, let id = draft.communityID, let client = app.client {
            Task {
                if let details = try? await client.community(id: id), community == nil {
                    community = details.community
                }
            }
        }
    }

    /// Clears the form and throws the draft and its picture away.
    private func startOver() {
        if let uploaded { Self.discard(uploaded, using: app.client) }
        uploaded = nil
        photo = nil
        title = ""
        link = ""
        bodyText = ""
        altText = ""
        isNSFW = community?.isNSFW ?? false
        restoredDraft = false
        removeDraft()
    }

    private var communitySection: some View {
        Section {
            if editing != nil, let community {
                communityLabel(community)
            } else {
                NavigationLink {
                    CommunityPicker { picked in
                        community = picked
                        if picked.isNSFW { isNSFW = true }
                    }
                } label: {
                    if let community {
                        communityLabel(community)
                    } else {
                        Label("Choose a community", systemImage: "person.3")
                    }
                }
            }
        }
    }

    private func communityLabel(_ community: Community) -> some View {
        HStack(spacing: 12) {
            AvatarView(url: community.iconURL, name: community.name, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(community.title).lineLimit(1)
                Text(community.fullName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func linkPreview(_ preview: LinkMetadata) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let pageTitle = preview.title {
                Text(pageTitle).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
            if let summary = preview.summary {
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            if let pageTitle = preview.title, pageTitle != title.trimmingCharacters(in: .whitespacesAndNewlines) {
                Button(title.isEmpty ? "Use as title" : "Replace title with this") {
                    title = String(pageTitle.prefix(PostDraft.titleLimit.upperBound))
                }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.borderless)
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Asks the instance what the link is, after typing pauses.
    private func fetchPreview(of link: URL?) async {
        guard let url = link, SafeLinks.isWebURL(url), let client = app.client else {
            preview = nil
            return
        }
        guard previewFor != url else { return }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        isFetchingPreview = true
        defer { isFetchingPreview = false }
        let found = try? await client.linkMetadata(for: url)
        guard !Task.isCancelled else { return }
        preview = found
        previewFor = url
    }

    private var titleSection: some View {
        Section {
            TextField("Title", text: $title, axis: .vertical)
                .lineLimit(1...4)
                .font(.headline)
                .onChange(of: title) { _, new in
                    // Lemmy titles are one line.
                    if new.contains(where: \.isNewline) {
                        title = new.replacingOccurrences(of: "\n", with: " ")
                        isBodyFocused = true
                    }
                }
        } footer: {
            HStack {
                if titleCount > 0 && titleCount < PostDraft.titleLimit.lowerBound {
                    Text("At least 3 characters.")
                }
                Spacer()
                Text("\(titleCount)/\(PostDraft.titleLimit.upperBound)")
                    .monospacedDigit()
                    .foregroundStyle(titleCount > PostDraft.titleLimit.upperBound ? .red : .secondary)
            }
        }
    }

    private var linkSection: some View {
        Section {
            if let uploaded {
                RemoteImage(url: uploaded.url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        Color(.secondarySystemBackground).frame(height: 160)
                    }
                }
                .frame(maxHeight: 280)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))

                TextField("Describe the image (alt text)", text: $altText, axis: .vertical)
                    .lineLimit(1...3)

                Button("Remove image", systemImage: "xmark.circle", role: .destructive) {
                    Self.discard(uploaded, using: app.client)
                    self.uploaded = nil
                    if trimmedLink == uploaded.url.absoluteString { link = "" }
                    altText = ""
                    photo = nil
                }
            } else {
                TextField("Link (optional)", text: $link)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if let url = parsedLink {
                    if isFetchingPreview {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Getting the page's title…").font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else if let preview, previewFor == url, !preview.isEmpty {
                        linkPreview(preview)
                    }
                }

                // PhotosPicker builds its label off the main actor, so pass a plain copy.
                let uploading = isUploading
                PhotosPicker(selection: $photo, matching: .images, photoLibrary: .shared()) {
                    HStack {
                        Label(uploading ? "Uploading…" : "Add an image", systemImage: "photo")
                        if uploading {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isUploading || !trimmedLink.isEmpty)
            }
        } footer: {
            if linkIsInvalid {
                Text("Enter a web address starting with https://").foregroundStyle(.red)
            } else if uploaded == nil {
                Text("Images are uploaded to your instance. Location and camera details are removed first.")
            }
        }
    }

    // MARK: Actions

    /// Each community has its own tags, so they are fetched again when the community changes.
    private func loadTags() async {
        guard let community, let client = app.client, client.hasPostTags else {
            availableTags = nil
            return
        }
        if editing == nil { chosenTags = [] }
        availableTags = nil
        // Optional: if they don't load, the post goes without them.
        let tags = try? await client.community(id: community.id).tags
        guard !Task.isCancelled else { return }
        availableTags = tags
    }

    @MainActor
    private func upload(_ item: PhotosPickerItem) async {
        guard let client = app.client else { return }
        isUploading = true
        defer { isUploading = false }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else {
                throw ImagePreparation.Failure.unreadable
            }
            // Decoding and re-encoding a large photo is slow; keep it off the main thread.
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparation.prepare(original)
            }.value
            let image = try await client.uploadImage(prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
            guard !Task.isCancelled else {
                // The composer closed while the upload was running.
                Self.discard(image, using: client)
                return
            }
            uploaded = image
            link = image.url.absoluteString
        } catch is ImagePreparation.Failure {
            error = String(localized: "This image could not be read. Try another one.")
            photo = nil
        } catch {
            self.error = error.localizedDescription
            photo = nil
        }
    }

    /// Deletes an upload that will not be posted. Best effort: if it fails, the image stays
    /// on the instance, as it would with Lemmy's own web interface.
    private static func discard(_ image: UploadedImage, using client: (any LemmyClient)?) {
        guard let client else { return }
        Task { try? await client.deleteImage(image) }
    }

    private func send() async {
        guard let client = app.client, let draft, canSend else { return }
        isSending = true
        defer { isSending = false }
        do {
            let saved = if let editing {
                try await client.editPost(id: editing.id, draft)
            } else {
                try await client.createPost(draft)
            }
            didPost = true
            if editing == nil { removeDraft() }
            onDone(saved)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
