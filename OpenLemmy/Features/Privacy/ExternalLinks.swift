import SafariServices
import SwiftUI
import UIKit
import OpenLemmyKit

/// App settings key: web links open in a Safari view inside the app. On by default.
enum ExternalLinkPrefs {
    static let inAppBrowserKey = "app.inAppBrowser"
}

/// App settings key: RedGifs links play in the post. Off by default, because it means asking
/// RedGifs' own servers for the video on the user's behalf.
enum VideoHostPrefs {
    static let redGifsKey = "app.redgifs"
}

extension View {
    /// Opens a link that leaves Lemmy. With Tor on it asks first and only offers the
    /// browser: Safari views and the browser don't use the app's Tor. Otherwise web links
    /// open in a Safari view inside the app (unless turned off), and mail links in Mail.
    func externalLinks(_ link: Binding<URL?>) -> some View {
        modifier(ExternalLinkModifier(link: link))
    }

    /// Opens a link in the default browser, never in a Safari view: for the app's own
    /// pages, such as its GitHub. With Tor on it asks first, as `externalLinks` does.
    func browserLinks(_ link: Binding<URL?>) -> some View {
        modifier(ExternalLinkModifier(link: link, alwaysBrowser: true))
    }
}

/// The app's own pages on the web.
enum AppLinks {
    static let github = URL(string: "https://github.com/OpenLemmyApp")!
    static let discussions = ProjectDocuments.repository.appending(path: "discussions")

    /// GitHub's bug report form (.github/ISSUE_TEMPLATE/bug_report.yml) with the app and
    /// iOS versions filled in. Nothing about the user or their accounts goes into the link.
    static var bugReport: URL {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return ProjectDocuments.repository.appending(path: "issues/new").appending(queryItems: [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "app-version", value: "\(version) (\(build))"),
            URLQueryItem(name: "ios-version", value: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
        ])
    }
}

private struct ExternalLinkModifier: ViewModifier {
    @Binding var link: URL?
    var alwaysBrowser = false
    @Environment(AppModel.self) private var app
    @AppStorage(ExternalLinkPrefs.inAppBrowserKey) private var inAppBrowser = true
    @State private var outsideTor: URL?
    @State private var inApp: IdentifiedURL?

    func body(content: Content) -> some View {
        content
            .onChange(of: link) { _, url in
                guard let url else { return }
                link = nil
                open(PrivacyPrefs.cleaned(url))
            }
            .confirmationDialog(
                "Open outside Tor?",
                isPresented: Binding(get: { outsideTor != nil }, set: { if !$0 { outsideTor = nil } }),
                titleVisibility: .visible,
                presenting: outsideTor
            ) { url in
                Button("Open in browser without Tor") { UIApplication.shared.open(url) }
                Button("Copy link") { UIPasteboard.general.url = url }
                Button("Cancel", role: .cancel) {}
            } message: { url in
                Text("\(url.host() ?? url.absoluteString) will see your IP address. The browser doesn't use the app's Tor connection.")
            }
            .fullScreenCover(item: $inApp) { item in
                SafariView(url: item.url)
                    .ignoresSafeArea()
            }
    }

    private func open(_ url: URL) {
        if app.tor.isEnabled {
            outsideTor = url
        } else if inAppBrowser, !alwaysBrowser, SafeLinks.isWebURL(url) {
            inApp = IdentifiedURL(url: url)
        } else {
            UIApplication.shared.open(url)
        }
    }
}

private struct IdentifiedURL: Identifiable {
    let id = UUID()
    let url: URL
}

/// Safari inside the app. It keeps its own cookies and history, apart from Safari's.
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = false
        configuration.barCollapsingEnabled = true
        let controller = SFSafariViewController(url: url, configuration: configuration)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
