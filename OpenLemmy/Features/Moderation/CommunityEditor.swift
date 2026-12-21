import SwiftUI
import PhotosUI
import OpenLemmyKit

/// Makes a community, or edits one you moderate.
struct CommunityEditor: View {
    /// Called after saving, with the new community when one was made.
    let onSaved: (Community?) -> Void
    private let communityID: Int?
    private let original: CommunityDraft

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CommunityDraft
    @State private var iconURL: URL?
    @State private var bannerURL: URL?
    @State private var iconItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    // A PhotosPicker inside a Menu never opens, so the picker opens from the view instead.
    @State private var pickingIcon = false
    @State private var pickingBanner = false
    @State private var busy: CommunityImageKind?
    @State private var imagesChanged = false
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var sidebarFocused: Bool

    init(editing details: CommunityDetails? = nil, onSaved: @escaping (Community?) -> Void) {
        self.onSaved = onSaved
        communityID = details?.community.id
        original = details?.draft ?? CommunityDraft()
        _draft = State(initialValue: details?.draft ?? CommunityDraft())
        _iconURL = State(initialValue: details?.community.iconURL)
        _bannerURL = State(initialValue: details?.community.bannerURL)
    }

    private var isNew: Bool { communityID == nil }
    private var hasChanges: Bool { draft != original }
    private var titleLength: Int { draft.title.trimmingCharacters(in: .whitespacesAndNewlines).count }

    private var isNameWrong: Bool { isNew && !draft.name.isEmpty && !CommunityDraft.isValidName(draft.name) }
    /// A title that was longer before may stay.
    private var isTitleTooLong: Bool { titleLength > CommunityDraft.maxTitleLength && draft.title != original.title }
    private var isSummaryTooLong: Bool { draft.summary.count > CommunityDraft.maxSummaryLength }
    private var isSidebarTooLong: Bool { draft.sidebar.count > CommunityDraft.maxSidebarLength }
    private var hasProblem: Bool { isNameWrong || isTitleTooLong || isSummaryTooLong || isSidebarTooLong }

    private var canSave: Bool {
        guard hasChanges, !hasProblem, busy == nil else { return false }
        return isNew ? !draft.name.isEmpty && titleLength >= 3 : draft.title == original.title || titleLength >= 3
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        TextField("Name", text: $draft.name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } footer: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "!\(draft.name.isEmpty ? "name" : draft.name)@\(app.activeAccount?.host ?? "")")
                            if isNameWrong {
                                Text("A name has 3 to 20 small letters, digits or underscores.").foregroundStyle(.red)
                            } else {
                                Text("The name can't be changed later.")
                            }
                        }
                    }
                } else {
                    Section {
                        imageRow(.banner, title: "Banner", item: $bannerItem, current: bannerURL)
                        imageRow(.icon, title: "Icon", item: $iconItem, current: iconURL)
                    } footer: {
                        Text("Location and camera details are removed from images before they are uploaded. Pictures change right away.")
                    }
                }
                Section {
                    TextField("Title", text: $draft.title)
                } header: {
                    Text("Title")
                } footer: {
                    counter(titleLength, of: CommunityDraft.maxTitleLength, isOver: isTitleTooLong)
                }
                if app.client?.hasCommunitySummary == true {
                    Section {
                        TextField("One line about the community", text: $draft.summary, axis: .vertical).lineLimit(1...3)
                            .keepsOneLine($draft.summary)
                    } header: {
                        Text("Summary")
                    } footer: {
                        counter(draft.summary.count, of: CommunityDraft.maxSummaryLength, isOver: isSummaryTooLong)
                    }
                }
                Section {
                    MarkdownEditor(text: $draft.sidebar, placeholder: "What it is about, and its rules", minHeight: 140, isFocused: $sidebarFocused)
                } header: {
                    Text("Description")
                } footer: {
                    if isSidebarTooLong {
                        counter(draft.sidebar.count, of: CommunityDraft.maxSidebarLength, isOver: true)
                    }
                }
                Section {
                    Toggle("NSFW community", isOn: $draft.isNSFW)
                    Toggle("Only moderators can post", isOn: $draft.postingRestrictedToMods)
                }
                if app.client?.hasLemmy1Moderation == true {
                    Section {
                        Picker("Who can see it", selection: $draft.visibility) {
                            ForEach(CommunityVisibility.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } footer: {
                        Text(draft.visibility.explanation)
                    }
                }
            }
            .navigationTitle(isNew ? "New community" : "Edit community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(isNew ? "Create" : "Save") { Task { await save() } }.disabled(!canSave)
                    }
                }
            }
            // An alert, as the keyboard or the long form could hide a message in it.
            .alert(isNew ? "Couldn't make the community" : "Couldn't save",
                   isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
            .interactiveDismissDisabled(hasChanges || busy != nil || isSaving || imagesChanged)
            .photosPicker(isPresented: $pickingIcon, selection: $iconItem, matching: .images)
            .photosPicker(isPresented: $pickingBanner, selection: $bannerItem, matching: .images)
            .onChange(of: iconItem) { _, item in if let item { Task { await setImage(.icon, item) } } }
            .onChange(of: bannerItem) { _, item in if let item { Task { await setImage(.banner, item) } } }
        }
    }

    private func counter(_ count: Int, of limit: Int, isOver: Bool) -> some View {
        Text(verbatim: "\(count)/\(limit)").foregroundStyle(isOver ? Color.red : .secondary)
    }

    private func imageRow(
        _ kind: CommunityImageKind, title: LocalizedStringKey, item: Binding<PhotosPickerItem?>, current: URL?
    ) -> some View {
        HStack(spacing: 12) {
            Group {
                if let current {
                    RemoteImage(url: current) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Color.secondary.opacity(0.2) }
                    }
                } else {
                    Color.secondary.opacity(0.15).overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                }
            }
            .frame(width: kind == .icon ? 48 : 86, height: 48)
            .clipShape(kind == .icon ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))

            Text(title)
            Spacer()
            if busy == kind {
                ProgressView()
            } else {
                Menu {
                    Button("Choose photo", systemImage: "photo.on.rectangle") {
                        if kind == .icon { pickingIcon = true } else { pickingBanner = true }
                    }
                    if current != nil {
                        Button("Remove", systemImage: "trash", role: .destructive) { Task { await removeImage(kind) } }
                    }
                } label: {
                    Text("Change")
                }
                .disabled(busy != nil)
            }
        }
    }

    // MARK: Actions

    private func setImage(_ kind: CommunityImageKind, _ item: PhotosPickerItem) async {
        guard let client = app.client, let communityID else { return }
        busy = kind
        error = nil
        defer {
            busy = nil
            iconItem = nil
            bannerItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ImagePreparation.Failure.unreadable }
            let size = kind == .icon ? 1024 : 2048
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparation.prepare(data, maxPixelSize: size)
            }.value
            try await client.setCommunityImage(
                kind, communityID: communityID, data: prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
            imagesChanged = true
            await reloadImages()
        } catch is ImagePreparation.Failure {
            error = String(localized: "This image could not be read. Try another one.")
        } catch {
            self.error = error.shownMessage
        }
    }

    private func removeImage(_ kind: CommunityImageKind) async {
        guard let client = app.client, let communityID else { return }
        busy = kind
        error = nil
        defer { busy = nil }
        do {
            try await client.removeCommunityImage(kind, communityID: communityID)
            imagesChanged = true
            await reloadImages()
        } catch {
            self.error = error.shownMessage
        }
    }

    private func reloadImages() async {
        guard let client = app.client, let communityID,
              let fresh = try? await client.community(id: communityID).community else { return }
        iconURL = fresh.iconURL
        bannerURL = fresh.bannerURL
    }

    private func save() async {
        guard let client = app.client else { return }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            if let communityID {
                try await client.editCommunity(id: communityID, draft, from: original)
                onSaved(nil)
            } else {
                onSaved(try await client.createCommunity(draft))
            }
            dismiss()
        } catch let failure as LemmyError where isNew && failure.isAlreadyTaken {
            error = String(localized: "There is already a community with this name here.")
        } catch {
            self.error = error.shownMessage
        }
    }

    private func close() {
        if imagesChanged { onSaved(nil) }
        dismiss()
    }
}

extension CommunityVisibility {
    var title: LocalizedStringKey {
        switch self {
        case .public: "Everybody"
        case .unlisted: "Unlisted"
        case .localOnlyPublic: "This instance only"
        case .localOnlyPrivate: "Signed-in people here"
        case .private: "Approved people"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .public: "Anyone on any instance can find, read and join it."
        case .unlisted: "Anyone with the link can read and join it, but it is left out of community lists and the Local and All feeds."
        case .localOnlyPublic: "It is not shared with other instances. Anyone can read it here, and only people with an account here can take part."
        case .localOnlyPrivate: "It is not shared with other instances, and only people signed in here can read it."
        case .private: "People ask to join, and a moderator approves them before they can read or post. Requests show up in Join requests."
        }
    }
}
