import SwiftUI
import OpenLemmyKit

/// Any list that comes from the server a page at a time: the modlog, people, instances,
/// multi-communities. Change `loader` and call `reload` when a filter changes.
@MainActor
@Observable
final class PagedListModel<Item: Identifiable & Sendable> {
    typealias Loader = @MainActor (any LemmyClient, String?) async throws -> Page<Item>

    private(set) var items: [Item] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var hasLoaded = false
    var loader: Loader

    private var cursor: String?
    private var isFinished = false
    /// Bumped on every reload so a slow page from an older filter is dropped.
    private var generation = 0

    init(loader: @escaping Loader) {
        self.loader = loader
    }

    func reload(using client: (any LemmyClient)?) async {
        generation += 1
        cursor = nil
        isFinished = false
        error = nil
        await load(using: client, replacing: true)
    }

    func loadMore(using client: (any LemmyClient)?) async {
        guard !isLoading, !isFinished else { return }
        await load(using: client, replacing: false)
    }

    func loadMoreIfNeeded(current item: Item, using client: (any LemmyClient)?) async {
        guard let index = items.firstIndex(where: { $0.id == item.id }), index >= items.count - 5 else { return }
        // Apart from the row's task, which ends when a fast scroll moves the row away.
        await Task { await loadMore(using: client) }.value
    }

    /// Takes out something deleted on screen.
    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
    }

    /// Applies a change made on screen, such as following.
    func replace(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
    }

    private func load(using client: (any LemmyClient)?, replacing: Bool) async {
        guard let client else { return }
        let started = generation
        isLoading = true
        defer { if started == generation { isLoading = false } }
        do {
            let page = try await loader(client, replacing ? nil : cursor)
            guard started == generation else { return }
            if replacing {
                items = page.items
            } else {
                let known = Set(items.map(\.id))
                items += page.items.filter { !known.contains($0.id) }
            }
            cursor = page.nextCursor
            isFinished = page.nextCursor == nil || page.items.isEmpty
            hasLoaded = true
        } catch {
            guard started == generation, !(error is CancellationError) else { return }
            self.error = error.shownMessage
            hasLoaded = true
        }
    }
}

/// The last row of a paged list: a spinner, the error with a retry, or the empty state.
struct PagedListFooter<Item: Identifiable & Sendable>: View {
    let model: PagedListModel<Item>
    let emptyTitle: LocalizedStringKey
    let emptyImage: String
    var emptyMessage: LocalizedStringKey? = nil

    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let failure = model.error {
                VStack(spacing: 8) {
                    Text(failure).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Try again") {
                        Task {
                            if model.items.isEmpty { await model.reload(using: app.client) } else { await model.loadMore(using: app.client) }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else if model.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16)
            } else if model.items.isEmpty, model.hasLoaded {
                ContentUnavailableView(emptyTitle, systemImage: emptyImage, description: emptyMessage.map { Text($0) })
            }
        }
        .listRowSeparator(.hidden)
    }
}

/// A search field that sits at the top of a directory list.
struct DirectorySearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }
}
