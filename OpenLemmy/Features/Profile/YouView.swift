import SwiftUI
import OpenLemmyKit

/// The You tab: your own profile, with account switching and settings on top.
struct YouView: View {
    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var path: [HomeRoute] = []
    @State private var isShowingAccounts = false
    @State private var isShowingSettings = false
    @State private var isEditingProfile = false
    @State private var isComposing = false
    @State private var reloadToken = 0

    private var myID: Int? { app.myPersonID }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let myID, app.activeAccount?.isGuest == false {
                    ProfileView(
                        personID: myID, isMe: true, reloadToken: reloadToken,
                        onEdit: { isEditingProfile = true },
                        topBar: { _ in topBar }
                    )
                    .id(myID)
                } else {
                    GuestYouView { topBar }
                }
            }
            .homeRouteDestinations()
        }
        .routes(into: $path)
        .sheet(isPresented: $isShowingAccounts) {
            AccountsSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsMenu(onEditProfile: {
                isShowingSettings = false
                isEditingProfile = true
            })
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isEditingProfile) {
            EditProfileView {
                reloadToken += 1
                Task { await app.refreshSession() }
            }
        }
        .sheet(isPresented: $isComposing) {
            PostComposer { post in
                reloadToken += 1
                path.append(.post(post))
            }
        }
        .onChange(of: app.sessionID) { path = [] }
        .onChange(of: home.restoredContent) { reloadToken += 1 }
    }

    private var topBar: some View {
        HStack {
            Button { isShowingAccounts = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 19, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.bold())
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassBackground(in: Capsule())
            .accessibilityLabel("Switch account")

            Spacer()

            HStack(spacing: 0) {
                barButton("Search", systemImage: "magnifyingglass") { path.append(.search) }
                barButton("New post", systemImage: "plus") {
                    if app.requireSignIn() { isComposing = true }
                }
                if let link = app.me?.person.actorID {
                    ShareLink(item: link) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .tint(.primary)
                    .accessibilityLabel("Share profile")
                }
                barButton("Settings", systemImage: "gear") { isShowingSettings = true }
            }
            .padding(.horizontal, 4)
            .glassBackground(in: Capsule())
        }
    }

    private func barButton(_ label: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Shown on the You tab while browsing as a guest.
private struct GuestYouView<TopBar: View>: View {
    @ViewBuilder var topBar: () -> TopBar
    @Environment(AppModel.self) private var app
    @State private var isAddingAccount = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "eyeglasses")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("You're browsing incognito")
                .font(.title2.bold())
            Text("Sign in or create an account to vote, post, comment and have a profile.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            // Honest about where posts come from: some instance has to serve them.
            Text("Posts are read from \(app.activeAccount?.host ?? "an instance") without an account. It sees your IP address unless Tor is on.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(spacing: 12) {
                Button {
                    app.isSignInSheetShown = true
                } label: {
                    Text("Sign in").frame(maxWidth: .infinity)
                }
                .buttonStyle(.accentProminent)
                Button {
                    isAddingAccount = true
                } label: {
                    Text("Create an account").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
        .safeAreaInset(edge: .top) { topBar().padding(.horizontal, 16) }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isAddingAccount) {
            // They chose to make an account: straight to picking where, not the welcome again.
            OnboardingFlow(startsAtInstancePicker: true, onFinish: { isAddingAccount = false })
                .appAccent()
        }
    }
}

/// Switch between saved accounts, or add one. Opens from the top-left button.
struct AccountsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isAddingAccount = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(app.accounts.accounts) { account in
                    Button {
                        Task { await app.activate(account) }
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: account.avatarURL, name: account.username ?? account.host, size: 40)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(account.displayName ?? account.shownName)
                                    .font(.headline)
                                Text(account.username.map { "u/\($0)@\(account.host)" } ?? account.shownPlace)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if account.id == app.activeAccount?.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }
                    }
                    .tint(.primary)
                    .swipeActions {
                        // Red by its own tint: the row's white tint would otherwise turn
                        // the button white, its label with it.
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            Task { await app.signOut(account) }
                        }
                        .tint(.red)
                    }
                }
                Button {
                    isAddingAccount = true
                } label: {
                    Label("Add account", systemImage: "plus.circle")
                }
            }
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $isAddingAccount) {
                OnboardingFlow(onFinish: {
                    isAddingAccount = false
                    dismiss()
                })
            }
        }
    }
}
