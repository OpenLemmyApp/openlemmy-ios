import SwiftUI
import OpenLemmyKit

/// In place of an NSFW post or community when the account doesn't show NSFW. The app has no
/// switch to turn it on: App Review Guideline 1.2 wants that done on the service's website.
struct NSFWHiddenView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    var body: some View {
        ContentUnavailableView {
            Label("NSFW content is hidden", systemImage: "eye.slash")
        } description: {
            if let instance = app.instance, isSignedIn, !instance.allowsNSFW {
                Text("\(instance.host) doesn't allow NSFW content.")
            } else if isSignedIn {
                Text("To show it, sign in on your instance's website, turn on “Show NSFW content” in its settings and save. Then come back here.")
            } else {
                Text("It never shows when you look around without an account.")
            }
        } actions: {
            if isSignedIn, app.instance?.allowsNSFW != false { InstanceSettingsButton() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            GlassIconButton("Close", systemImage: "xmark") { dismiss() }
                .padding(.horizontal, 16)
                .clearOfSheetEdge()
        }
        .toolbar(.hidden, for: .navigationBar)
        // Back from the website, where it may have been turned on.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isSignedIn { Task { await app.refreshSession() } }
        }
    }
}

/// Opens the account's settings on its instance's website, in the browser: that is where
/// people are signed in, and a Safari view inside the app would not share it.
struct InstanceSettingsButton: View {
    @Environment(AppModel.self) private var app
    @State private var link: URL?

    var body: some View {
        if let host = app.activeAccount?.host, let url = URL(string: "https://\(host)/settings") {
            Button("Open settings on \(host)") { link = url }
                .browserLinks($link)
        }
    }
}
