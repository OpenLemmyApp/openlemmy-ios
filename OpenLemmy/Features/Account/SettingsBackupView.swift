import SwiftUI
import UniformTypeIdentifiers
import OpenLemmyKit

/// Saves the account's settings, follows, saved items and blocks to a file, and restores them.
struct SettingsBackupView: View {
    @Environment(AppModel.self) private var app
    @State private var isExporting = false
    @State private var savingFile: BackupFile?
    @State private var choosingFile = false
    @State private var opened: OpenedBackup?
    @State private var message: Message?

    private struct Message {
        var text: String
        var isError = false
    }

    var body: some View {
        List {
            if let message {
                Section {
                    Label(message.text, systemImage: message.isError ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(message.isError ? .red : .primary)
                }
            }
            Section {
                Button { Task { await export() } } label: {
                    HStack {
                        Label("Save a backup…", systemImage: "square.and.arrow.down")
                        if isExporting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isExporting)
                if let held = app.heldBackup {
                    Button { savingFile = BackupFile(backup: held.backup) } label: {
                        Label {
                            Text("Save the one from \(held.date, format: .dateTime.hour().minute()) again…")
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            } footer: {
                Text("The file has your name, bio and settings, the communities you follow, what you saved, and everyone and everything you blocked. It doesn't have your password, email address, posts or comments. Anyone who can open the file can read it.")
            }
            Section {
                Button { choosingFile = true } label: {
                    Label("Restore from a file…", systemImage: "arrow.up.doc")
                }
            } footer: {
                Text("Works with a backup from any Lemmy account, so you can also use it to move to another instance. You choose what to restore before anything changes.")
            }
            Section {} footer: {
                Text("Instances usually allow one of these a day, saving or restoring. If you are moving, save from the old account and restore on the new one.")
            }
        }
        .navigationTitle("Back up and restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: Binding(get: { savingFile != nil }, set: { if !$0 { savingFile = nil } }),
            document: savingFile, contentType: .json, defaultFilename: filename
        ) { result in
            switch result {
            case .success: message = Message(text: String(localized: "Backup saved."))
            case let .failure(error): message = Message(text: error.localizedDescription, isError: true)
            }
        }
        // On its own view: one view can't have both file sheets.
        .background {
            Color.clear.fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
                open(result)
            }
        }
        .sheet(item: $opened) { opened in
            RestoreBackupView(backup: opened.backup) {
                message = Message(text: String(localized: "Restore started. The instance adds communities, saved items and blocks one by one, which can take several minutes. It doesn't report the ones it can't find."))
            }
        }
    }

    private var filename: String {
        let name = app.activeAccount?.title.trimmingCharacters(in: CharacterSet(charactersIn: "@")) ?? "account"
        return "lemmy-\(name)-\((app.heldBackup?.date ?? .now).formatted(.iso8601.year().month().day()))"
    }

    private func export() async {
        guard let client = app.client, let account = app.activeAccount else { return }
        isExporting = true
        message = nil
        defer { isExporting = false }
        do {
            let backup = try await client.exportSettings()
            // Kept, because closing the save sheet would otherwise cost the day's only try.
            app.holdBackup(backup, for: account)
            guard app.activeAccount?.id == account.id else { return }
            savingFile = BackupFile(backup: backup)
        } catch {
            message = Message(text: error.localizedDescription, isError: true)
        }
    }

    private func open(_ result: Result<URL, any Error>) {
        message = nil
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // 10,000 addresses come to a few megabytes at most.
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 20_000_000 {
                throw SettingsBackup.Problem.notABackup
            }
            let backup = try SettingsBackup(file: Data(contentsOf: url))
            opened = OpenedBackup(backup: backup)
        } catch {
            message = Message(text: error.localizedDescription, isError: true)
        }
    }
}

private struct OpenedBackup: Identifiable {
    let id = UUID()
    let backup: SettingsBackup
}

private struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let backup: SettingsBackup

    init(backup: SettingsBackup) { self.backup = backup }

    init(configuration: ReadConfiguration) throws {
        backup = try SettingsBackup(file: configuration.file.regularFileContents ?? Data())
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try backup.fileData())
    }
}

/// Shows what is in a backup and lets the user pick what to restore.
private struct RestoreBackupView: View {
    let backup: SettingsBackup
    let onStarted: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<SettingsBackup.Part>
    @State private var isWorking = false
    @State private var failure: String?

    init(backup: SettingsBackup, onStarted: @escaping () -> Void) {
        self.backup = backup
        self.onStarted = onStarted
        _chosen = State(initialValue: backup.parts)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(SettingsBackup.Part.allCases.filter(backup.parts.contains), id: \.self) { part in
                        Toggle(isOn: Binding(
                            get: { chosen.contains(part) },
                            set: { if $0 { chosen.insert(part) } else { chosen.remove(part) } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(part))
                                Text(detail(part)).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Restore to \(app.activeAccount?.title ?? "")")
                        .textCase(nil)
                } footer: {
                    Text("Communities, saved items and blocks are added to what you already have. Profile and settings replace the current ones. Pictures are not restored.")
                }
                .disabled(isWorking)
                Section {
                    Button { restore() } label: {
                        HStack {
                            Text("Restore").bold()
                            if isWorking {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(chosen.isEmpty || isWorking)
                } footer: {
                    if let failure {
                        Text(failure).foregroundStyle(.red)
                    } else {
                        Text("This uses the instance's backup allowance, usually one a day.")
                    }
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
        }
    }

    private func title(_ part: SettingsBackup.Part) -> LocalizedStringKey {
        switch part {
        case .profile: "Profile"
        case .settings: "Settings"
        case .communities: "Communities"
        case .saved: "Saved"
        case .blocks: "Blocked"
        }
    }

    private func detail(_ part: SettingsBackup.Part) -> LocalizedStringKey {
        switch part {
        case .profile:
            if let name = backup.displayName { "Name “\(name)” and bio" } else { "Bio and other profile details" }
        case .settings: "NSFW, bots, email notifications, website defaults"
        case .communities: "\(backup.communityCount) followed"
        case .saved: "Posts: \(backup.savedPostCount), comments: \(backup.savedCommentCount)"
        case .blocks: "People: \(backup.blockedPersonCount), communities: \(backup.blockedCommunityCount), instances: \(backup.blockedInstanceCount)"
        }
    }

    private func restore() {
        guard let client = app.client else { return }
        failure = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await client.importSettings(backup, parts: chosen)
                onStarted()
                dismiss()
                await app.settingsRestored()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
