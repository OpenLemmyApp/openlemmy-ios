import SwiftUI
import PhotosUI
import OpenLemmyKit

/// Change your display name, bio, profile picture and banner.
struct EditProfileView: View {
    let onSaved: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""
    @State private var bio = ""
    @State private var original: (name: String, bio: String)?
    @State private var profile: PersonProfile?
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var busy: ProfileImageKind?
    @State private var isSaving = false
    @State private var error: String?
    @State private var imagesChanged = false
    @State private var colourFor: ProfileImageKind?
    /// A PhotosPicker inside a Menu never opens (the menu closes and takes it along),
    /// so the menu only says which picture, and the picker opens from the form.
    @State private var pickingAvatar = false
    @State private var pickingBanner = false
    @FocusState private var bioFocused: Bool
    @AppStorage(LemmingPrefs.key) private var savedLemming = Data()

    private var hasLemming: Bool { LemmingLook.decode(savedLemming) != nil }

    private var hasTextChanges: Bool {
        guard let original else { return false }
        return displayName != original.name || bio != original.bio
    }

    private var problem: String? {
        if displayName.count > ProfileLimits.displayName {
            return String(localized: "Display name can be at most \(ProfileLimits.displayName) characters.")
        }
        if bio.count > ProfileLimits.bio {
            return String(localized: "Bio can be at most \(ProfileLimits.bio) characters.")
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    imageRow(.banner, title: "Banner", item: $bannerItem, current: profile?.bannerURL)
                    imageRow(.avatar, title: "Profile picture", item: $avatarItem, current: profile?.person.avatarURL)
                } footer: {
                    Text("Location and camera details are removed from images before they are uploaded. Pictures change right away.")
                }

                Section {
                    TextField("Display name", text: $displayName)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Display name")
                } footer: {
                    Text("Shown instead of your username. Your username can't be changed. \(displayName.count)/\(ProfileLimits.displayName)")
                }

                Section {
                    MarkdownEditor(text: $bio, placeholder: "Tell people about yourself", minHeight: 120, isFocused: $bioFocused, allowsAttachments: false)
                } header: {
                    Text("Bio")
                } footer: {
                    Text("\(bio.count)/\(ProfileLimits.bio)")
                        .foregroundStyle(bio.count > ProfileLimits.bio ? .red : .secondary)
                }

                if let message = problem ?? error {
                    Section { Text(message).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(original == nil)
            .overlay { if original == nil && error == nil { ProgressView() } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { close() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(!hasTextChanges || problem != nil || busy != nil)
                    }
                }
            }
            .interactiveDismissDisabled(hasTextChanges || busy != nil)
            .task { await load() }
            .photosPicker(isPresented: $pickingAvatar, selection: $avatarItem, matching: .images)
            .photosPicker(isPresented: $pickingBanner, selection: $bannerItem, matching: .images)
            .onChange(of: avatarItem) { _, item in if let item { Task { await setImage(.avatar, item) } } }
            .onChange(of: bannerItem) { _, item in if let item { Task { await setImage(.banner, item) } } }
            .sheet(item: $colourFor) { kind in
                ColourImageSheet(kind: kind) { data in
                    Task { await upload(kind, data: data, filename: "colour.png", mimeType: "image/png") }
                }
            }
        }
        .plainSheet()
    }

    @ViewBuilder
    private func imageRow(_ kind: ProfileImageKind, title: LocalizedStringKey, item: Binding<PhotosPickerItem?>, current: URL?) -> some View {
        HStack(spacing: 12) {
            Group {
                if let current {
                    RemoteImage(url: current) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Color.secondary.opacity(0.2) }
                    }
                } else {
                    Color.secondary.opacity(0.15)
                        .overlay(Image(systemName: kind == .avatar ? "person.fill" : "photo").foregroundStyle(.secondary))
                }
            }
            .frame(width: kind == .avatar ? 48 : 86, height: 48)
            .clipShape(kind == .avatar ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))

            Text(title)
            Spacer()
            if busy == kind {
                ProgressView()
            } else {
                Menu {
                    Button("Choose photo", systemImage: "photo.on.rectangle") {
                        if kind == .avatar { pickingAvatar = true } else { pickingBanner = true }
                    }
                    // Opaque, so it looks the same on every app's background.
                    if kind == .avatar, hasLemming {
                        Button("Use my lemming", systemImage: "face.smiling") {
                            guard let data = LemmingPrefs.savedAvatarPNG() else { return }
                            Task { await upload(.avatar, data: data, filename: "lemming.png", mimeType: "image/png") }
                        }
                    }
                    Button("Use a colour", systemImage: "paintpalette") { colourFor = kind }
                    if current != nil {
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            Task { await removeImage(kind) }
                        }
                    }
                } label: {
                    Text("Change")
                }
                .disabled(busy != nil)
            }
        }
    }

    // MARK: Actions

    private func load() async {
        guard original == nil, let client = app.client, let id = app.me?.person.id else { return }
        do {
            let fresh = try await client.personProfile(id: id)
            profile = fresh
            displayName = fresh.person.displayName ?? ""
            bio = fresh.bio ?? ""
            original = (displayName, bio)
        } catch {
            self.error = error.shownMessage
        }
    }

    private func reloadProfile() async {
        guard let client = app.client, let id = app.me?.person.id,
              let fresh = try? await client.personProfile(id: id) else { return }
        profile = fresh
    }

    private func setImage(_ kind: ProfileImageKind, _ item: PhotosPickerItem) async {
        defer {
            avatarItem = nil
            bannerItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw ImagePreparation.Failure.unreadable
            }
            // Banners need more width than profile pictures.
            let size = kind == .avatar ? 1024 : 2048
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparation.prepare(data, maxPixelSize: size)
            }.value
            await upload(kind, data: prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
        } catch {
            self.error = String(localized: "This image could not be read. Try another one.")
        }
    }

    private func upload(_ kind: ProfileImageKind, data: Data, filename: String, mimeType: String) async {
        guard let client = app.client else { return }
        busy = kind
        error = nil
        defer { busy = nil }
        do {
            try await client.setProfileImage(kind, data: data, filename: filename, mimeType: mimeType)
            imagesChanged = true
            await reloadProfile()
            // The tab bar, side menu and account list show the new picture at once.
            await app.refreshSession()
        } catch {
            self.error = error.shownMessage
        }
    }

    private func removeImage(_ kind: ProfileImageKind) async {
        guard let client = app.client else { return }
        busy = kind
        error = nil
        defer { busy = nil }
        do {
            try await client.removeProfileImage(kind)
            imagesChanged = true
            await reloadProfile()
            await app.refreshSession()
        } catch {
            self.error = error.shownMessage
        }
    }

    private func save() async {
        guard let client = app.client else { return }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            try await client.saveProfile(
                displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                bio: bio.trimmingCharacters(in: .whitespacesAndNewlines))
            onSaved()
            dismiss()
        } catch {
            self.error = error.shownMessage
        }
    }

    private func close() {
        if imagesChanged { onSaved() }
        dismiss()
    }
}

extension ProfileImageKind: @retroactive Identifiable {
    public var id: Self { self }
}

/// Picks a colour and turns it into a plain picture to use as a banner or profile picture.
private struct ColourImageSheet: View {
    let kind: ProfileImageKind
    let onUse: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var colour = Color(red: 0.36, green: 0.42, blue: 0.75)

    private var pixelSize: CGSize {
        kind == .avatar ? CGSize(width: 512, height: 512) : CGSize(width: 1500, height: 500)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if kind == .avatar {
                            Circle().fill(colour).frame(width: 120, height: 120)
                        } else {
                            RoundedRectangle(cornerRadius: 12).fill(colour).aspectRatio(3, contentMode: .fit)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    ColorPicker("Colour", selection: $colour, supportsOpacity: false)
                } footer: {
                    Text("The colour is uploaded to your instance as a plain picture.")
                }
            }
            .navigationTitle(kind == .avatar ? "Profile picture" : "Banner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") {
                        if let data = render() { onUse(data) }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .plainSheet()
    }

    private func render() -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(colour)
        return UIGraphicsImageRenderer(size: pixelSize, format: format).pngData { context in
            fill.setFill()
            context.fill(CGRect(origin: .zero, size: pixelSize))
        }
    }
}
