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
    @FocusState private var bioFocused: Bool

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
                    MarkdownEditor(text: $bio, placeholder: "Tell people about yourself", minHeight: 120, isFocused: $bioFocused)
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
            .onChange(of: avatarItem) { _, item in if let item { Task { await setImage(.avatar, item) } } }
            .onChange(of: bannerItem) { _, item in if let item { Task { await setImage(.banner, item) } } }
        }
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
                    PhotosPicker(selection: item, matching: .images) {
                        Label("Choose photo", systemImage: "photo.on.rectangle")
                    }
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
            self.error = error.localizedDescription
        }
    }

    private func reloadProfile() async {
        guard let client = app.client, let id = app.me?.person.id,
              let fresh = try? await client.personProfile(id: id) else { return }
        profile = fresh
    }

    private func setImage(_ kind: ProfileImageKind, _ item: PhotosPickerItem) async {
        guard let client = app.client else { return }
        busy = kind
        error = nil
        defer {
            busy = nil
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
            try await client.setProfileImage(kind, data: prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
            imagesChanged = true
            await reloadProfile()
        } catch is ImagePreparation.Failure {
            error = String(localized: "This image could not be read. Try another one.")
        } catch {
            self.error = error.localizedDescription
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
        } catch {
            self.error = error.localizedDescription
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
            self.error = error.localizedDescription
        }
    }

    private func close() {
        if imagesChanged { onSaved() }
        dismiss()
    }
}
