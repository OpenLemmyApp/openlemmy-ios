import SwiftUI
import OpenLemmyKit

/// Pick where a post goes: communities you follow first, or search all known ones.
struct CommunityPicker: View {
    let onPick: (Community) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Community] = []
    @State private var isSearching = false
    @State private var error: String?

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var followed: [Community] {
        let all = (app.me?.follows ?? []).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !trimmedQuery.isEmpty else { return all }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(trimmedQuery) || $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        List {
            if !followed.isEmpty {
                Section("Communities you follow") {
                    ForEach(followed) { row($0) }
                }
            }
            if !trimmedQuery.isEmpty {
                Section("Search results") {
                    if isSearching {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error {
                        Text(error).foregroundStyle(.secondary)
                    } else if results.isEmpty {
                        Text("No communities found.").foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { row($0) }
                    }
                }
            } else if followed.isEmpty {
                Text("Search for a community to post in.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Choose a community")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search communities")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: trimmedQuery) { await search() }
    }

    private func row(_ community: Community) -> some View {
        Button {
            onPick(community)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                AvatarView(url: community.iconURL, name: community.name, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(community.title).foregroundStyle(.primary).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(community.fullName)
                        if let subscribers = community.subscribers {
                            Text("· \(subscribers.compact) members")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                if community.isNSFW {
                    Spacer()
                    Text("NSFW").font(.caption2.bold()).foregroundStyle(.red)
                }
            }
        }
        .tint(.primary)
    }

    private func search() async {
        let term = trimmedQuery
        guard term.count >= 2, let client = app.client else {
            results = []
            return
        }
        // Wait for typing to pause so every keystroke does not hit the server.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        isSearching = true
        error = nil
        defer { isSearching = false }
        do {
            let found = try await client.searchCommunities(term, limit: 20)
            guard !Task.isCancelled else { return }
            results = found
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
