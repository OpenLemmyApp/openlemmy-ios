import SwiftUI
import OpenLemmyKit

extension ProjectDocuments.Document {
    var title: String {
        switch self {
        case .privacy: String(localized: "Privacy policy")
        case .terms: String(localized: "Terms of use")
        case .acknowledgements: String(localized: "Acknowledgements")
        }
    }

    var systemImage: String {
        switch self {
        case .privacy: "hand.raised"
        case .terms: "doc.text"
        case .acknowledgements: "heart.text.square"
        }
    }
}

/// One of the project's texts, read from the repository so it is never built into the app.
struct ProjectDocumentView: View {
    let document: ProjectDocuments.Document
    @State private var text: String?
    @State private var failure: ProjectDocuments.Failure?
    @State private var error: String?
    @State private var link: URL?

    var body: some View {
        Group {
            if let text {
                ScrollView {
                    MarkdownView(text)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if failure == .notPublished {
                ContentUnavailableView {
                    Label("Not published yet", systemImage: document.systemImage)
                } description: {
                    Text("This text will be in OpenLemmy's repository on GitHub. It isn't there yet.")
                }
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't load it", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { Task { await load() } }
                    Button("Open on GitHub") { link = document.webURL }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .browserLinks($link)
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            text = try await ProjectDocuments.shared.text(of: document)
        } catch let failed as ProjectDocuments.Failure where failed == .notPublished {
            failure = failed
        } catch {
            self.error = error.shownMessage ?? String(localized: "Something went wrong.")
        }
    }
}

/// Found by pulling past the end of the side menu again and again: the time as Unix
/// counts it, second by second.
struct UnixTimeView: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 18) {
                Text(verbatim: "OpenLemmy's Unix Time")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(verbatim: String(Int(context.date.timeIntervalSince1970)))
                    .font(.system(size: 54, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: Int(context.date.timeIntervalSince1970))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("Seconds since 1 January 1970, 00:00 UTC.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}
