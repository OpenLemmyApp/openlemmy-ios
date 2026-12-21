import SwiftUI
import PhotosUI
import OpenLemmyKit

/// The instance's name, texts, pictures and sign-up rules. Rate limits, federation and
/// languages stay in Lemmy's web interface.
struct SiteSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var original: SiteSettings?
    @State private var draft = SiteSettings(name: "")
    @State private var loadError: String?
    @State private var iconItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    // A PhotosPicker inside a Menu never opens, so the picker opens from the view instead.
    @State private var pickingIcon = false
    @State private var pickingBanner = false
    @State private var busy: SiteImageKind?
    @State private var isSaving = false
    @State private var error: String?
    @State private var saved = false
    @FocusState private var sidebarFocused: Bool
    @FocusState private var legalFocused: Bool

    private var hasChanges: Bool { original.map { $0 != draft } ?? false }
    private var nameLength: Int { draft.name.trimmingCharacters(in: .whitespacesAndNewlines).count }
    private var hasProblem: Bool {
        nameLength == 0 || nameLength > SiteLimits.name || draft.summary.count > SiteLimits.summary
            || (draft.registrationMode == .requireApplication && draft.applicationQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    private var modes: [RegistrationMode] {
        app.client?.apiVersion == .v4 ? [.open, .requireApplication, .requireInvitation, .closed] : [.open, .requireApplication, .closed]
    }

    var body: some View {
        Group {
            if original != nil {
                form
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load the settings", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Instance settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if original != nil {
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }.disabled(!hasChanges || hasProblem || busy != nil)
                    }
                }
            }
        }
        .task { if original == nil { await load() } }
        .photosPicker(isPresented: $pickingIcon, selection: $iconItem, matching: .images)
            .photosPicker(isPresented: $pickingBanner, selection: $bannerItem, matching: .images)
            .onChange(of: iconItem) { _, item in if let item { Task { await setImage(.icon, item) } } }
        .onChange(of: bannerItem) { _, item in if let item { Task { await setImage(.banner, item) } } }
        .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .sensoryFeedback(.success, trigger: saved)
    }

    private var form: some View {
        Form {
            Section {
                imageRow(.banner, title: "Banner", item: $bannerItem, current: draft.bannerURL)
                imageRow(.icon, title: "Icon", item: $iconItem, current: draft.iconURL)
            } footer: {
                Text("Location and camera details are removed from images before they are uploaded. Pictures change right away.")
            }
            Section {
                TextField("Name", text: $draft.name)
            } header: {
                Text("Name")
            } footer: {
                counter(nameLength, of: SiteLimits.name)
            }
            Section {
                TextField("One line about the instance", text: $draft.summary, axis: .vertical).lineLimit(1...3)
                    .keepsOneLine($draft.summary)
            } header: {
                Text("Summary")
            } footer: {
                counter(draft.summary.count, of: SiteLimits.summary)
            }
            Section("Sidebar") {
                MarkdownEditor(text: $draft.sidebar, placeholder: "What the instance is about, and its rules", minHeight: 140, isFocused: $sidebarFocused)
            }
            Section {
                MarkdownEditor(text: $draft.legalInformation, placeholder: "Privacy policy, terms, contact", minHeight: 100, isFocused: $legalFocused)
            } header: {
                Text("Legal information")
            } footer: {
                Text("Shown on the instance's legal page.")
            }

            Section {
                Picker("Sign-up", selection: $draft.registrationMode) {
                    ForEach(modes, id: \.self) { Text($0.settingTitle).tag($0) }
                }
                if draft.registrationMode == .requireApplication {
                    TextField("Question for new people", text: $draft.applicationQuestion, axis: .vertical).lineLimit(2...8)
                    Toggle("Email admins about new applications", isOn: $draft.emailsAdminsAboutApplications)
                }
                Toggle("Require a verified email", isOn: $draft.emailVerificationRequired)
            } header: {
                Text("Joining")
            } footer: {
                Text(draft.registrationMode.settingExplanation)
            }

            Section {
                Toggle("Only admins can make communities", isOn: $draft.communityCreationAdminOnly)
                Toggle("Allow NSFW content", isOn: $draft.allowsNSFW)
                Toggle("Email admins about new reports", isOn: $draft.emailsAdminsAboutReports)
            }
            Section {
                Toggle("Private instance", isOn: $draft.isPrivate)
            } footer: {
                Text("Only people signed in here can see anything.")
            }
            Section {
                TextField("Content warning (optional)", text: $draft.contentWarning, axis: .vertical).lineLimit(1...4)
            } footer: {
                Text("Visitors see this before anything else, for instances with adult content.")
            }
        }
    }

    private func counter(_ count: Int, of limit: Int) -> some View {
        Text(verbatim: "\(count)/\(limit)").foregroundStyle(count > limit ? Color.red : .secondary)
    }

    private func imageRow(
        _ kind: SiteImageKind, title: LocalizedStringKey, item: Binding<PhotosPickerItem?>, current: URL?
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

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            let settings = try await client.siteSettings()
            original = settings
            draft = settings
        } catch {
            loadError = error.shownMessage
        }
    }

    /// Pictures are saved right away, so only they are taken from a fresh copy.
    private func reloadImages() async {
        guard let client = app.client, let fresh = try? await client.siteSettings() else { return }
        draft.iconURL = fresh.iconURL
        draft.bannerURL = fresh.bannerURL
        original?.iconURL = fresh.iconURL
        original?.bannerURL = fresh.bannerURL
    }

    private func setImage(_ kind: SiteImageKind, _ item: PhotosPickerItem) async {
        guard let client = app.client else { return }
        busy = kind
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
            try await client.setSiteImage(kind, data: prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
            await reloadImages()
        } catch is ImagePreparation.Failure {
            error = String(localized: "This image could not be read. Try another one.")
        } catch {
            self.error = error.shownMessage
        }
    }

    private func removeImage(_ kind: SiteImageKind) async {
        guard let client = app.client else { return }
        busy = kind
        defer { busy = nil }
        do {
            try await client.removeSiteImage(kind)
            await reloadImages()
        } catch {
            self.error = error.shownMessage
        }
    }

    private func save() async {
        guard let client = app.client, let original else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await client.save(draft, from: original)
            self.original = draft
            saved.toggle()
        } catch {
            self.error = error.shownMessage
        }
    }
}

extension RegistrationMode {
    var settingTitle: LocalizedStringKey {
        switch self {
        case .open: "Open sign-up"
        case .requireApplication: "With an application"
        case .requireInvitation: "With an invite"
        case .closed: "Closed"
        case .unknown: "Unknown"
        }
    }

    var settingExplanation: LocalizedStringKey {
        switch self {
        case .open: "Anyone can make an account."
        case .requireApplication: "New people answer your question, and an admin approves them in Applications."
        case .requireInvitation: "People need an invite link from somebody who already has an account."
        case .closed: "Nobody can make a new account."
        case .unknown: ""
        }
    }
}
