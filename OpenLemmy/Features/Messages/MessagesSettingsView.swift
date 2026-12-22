import SwiftUI
import OpenLemmyKit

/// The Messages tab's own settings. Everything here stays on this phone, and each choice
/// says plainly what it does and what it doesn't.
struct MessagesSettingsView: View {
    @Environment(ChatsModel.self) private var chats
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MessagesPrefs.lockKey) private var locksTab = false
    @AppStorage(MessagesPrefs.keepKey) private var keepsOnDevice = true

    @State private var messagesSize: Int64 = 0
    @State private var mediaSize: Int64 = 0
    @State private var settingWord = false
    @State private var newWord = ""
    @State private var confirmsRemovingWord = false
    @State private var confirmsDeletingMessages = false
    @State private var confirmsDeletingMedia = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                lockSection
                hiddenSection
                storageSection
                aboutSection
            }
            .navigationTitle("Message settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { measure() }
            .alert(chats.hasSecretWord ? "Change secret word" : "Set a secret word", isPresented: $settingWord) {
                SecureField("Secret word", text: $newWord)
                Button("Cancel", role: .cancel) { newWord = "" }
                Button("Save") {
                    do { try chats.setSecretWord(newWord) } catch { self.error = error.localizedDescription }
                    newWord = ""
                }
            } message: {
                Text("Type it into the search in Messages and tap Search to show hidden chats. It can't be shown to you again, and there is no way to recover it; only to remove it.")
            }
            .confirmationDialog("Remove the secret word?", isPresented: $confirmsRemovingWord, titleVisibility: .visible) {
                Button("Remove and show hidden chats", role: .destructive) {
                    Task {
                        guard await ChatsModel.authenticate(reason: String(localized: "Remove the secret word")) else { return }
                        do { try chats.setSecretWord(nil) } catch { self.error = error.localizedDescription }
                    }
                }
            } message: {
                Text("Every hidden chat goes back to the list.")
            }
            .confirmationDialog("Delete downloaded messages?", isPresented: $confirmsDeletingMessages, titleVisibility: .visible) {
                Button("Delete from this phone", role: .destructive) {
                    chats.deleteDownloaded()
                    dropOtherAccountsMessages()
                    measure()
                }
            } message: {
                Text("Only the copy on this phone is deleted. The messages stay on the server, and they download again when you open Messages. Pins, folders, hidden and locked chats stay.")
            }
            .confirmationDialog("Delete downloaded pictures and videos?", isPresented: $confirmsDeletingMedia, titleVisibility: .visible) {
                Button("Delete from this phone", role: .destructive) {
                    DeviceCaches.removeAll()
                    measure()
                }
            } message: {
                Text("This empties the cache of the whole app, not only Messages. Nothing is deleted from Lemmy; pictures download again when you see them.")
            }
            .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .plainSheet()
    }

    // MARK: Sections

    private var lockSection: some View {
        Section {
            Toggle("Lock Messages", isOn: $locksTab)
                .disabled(PrivacyShield.method == nil)
        } header: {
            Text("Lock")
        } footer: {
            if PrivacyShield.method == nil {
                Text("This phone has no passcode, so nothing can be locked.")
            } else {
                Text("Asks for \(PrivacyShield.method ?? "") before the Messages tab shows anything, each time the app comes back. Single chats can be locked from their menu (touch and hold a chat). This only locks this app on this phone: the same messages can be read on the website or in another app signed in to your account.")
            }
        }
    }

    private var hiddenSection: some View {
        Section {
            Button(chats.hasSecretWord ? "Change secret word" : "Set a secret word") { settingWord = true }
            if chats.hasSecretWord {
                Button("Remove secret word", role: .destructive) { confirmsRemovingWord = true }
            }
        } header: {
            Text("Hidden chats")
        } footer: {
            Text("Hide a chat from its menu. Hidden chats leave the list, the unread badge and search, and show only after you search for the secret word; they go away again when you leave the app. New messages in them still arrive, without a badge. They are hidden in this app on this phone only, not on the website or in other apps, and not from your instance's admins.")
        }
    }

    private var storageSection: some View {
        Section {
            Toggle("Keep messages on this phone", isOn: $keepsOnDevice)
                .onChange(of: keepsOnDevice) {
                    chats.storageChoiceChanged()
                    if !keepsOnDevice { dropOtherAccountsMessages() }
                    measure()
                }
            LabeledContent("Downloaded messages", value: messagesSize.formatted(.byteCount(style: .file)))
            Button("Delete downloaded messages", role: .destructive) { confirmsDeletingMessages = true }
            LabeledContent("Downloaded pictures and videos", value: mediaSize.formatted(.byteCount(style: .file)))
            Button("Delete downloaded pictures and videos", role: .destructive) { confirmsDeletingMedia = true }
        } header: {
            Text("Storage")
        } footer: {
            Text("Kept messages are encrypted with a key that never leaves this phone and are left out of iCloud and computer backups; so after restoring a backup they download again. Keeping them lets search find older messages and shows your chats before the server answers. Turned off, only what is on screen is kept, in memory.")
        }
    }

    private var aboutSection: some View {
        Section {
            Text("Lemmy messages are between two people. There are no group chats, voice messages or typing indicators.")
            Text("They are not end-to-end encrypted: the admins of your instance and of theirs can read them.")
            Text("Pictures and videos are uploaded to your instance and sent as a link. Anyone with the link can open them.")
            Text("Whether you read a message is not reliably shown to the sender, especially on another instance.")
        } header: {
            Text("About Lemmy messages")
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    /// The setting and the size shown cover every account on this phone, so the other
    /// accounts' kept messages go too, not only those of the one in use.
    private func dropOtherAccountsMessages() {
        let others = app.accounts.accounts.map(\.id).filter { $0 != app.activeAccount?.id }
        ChatArchive.dropMessages(of: others)
    }

    private func measure() {
        messagesSize = ChatsModel.storedSize
        mediaSize = DeviceCaches.size()
    }
}
