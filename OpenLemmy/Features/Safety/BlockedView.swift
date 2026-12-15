import SwiftUI
import OpenLemmyKit

/// The people, communities and instances you blocked, each with a way back.
struct BlockedView: View {
    enum Kind: Hashable { case people, communities, instances }

    @Environment(AppModel.self) private var app
    @State private var kind: Kind = .people
    @State private var working: Set<String> = []
    @State private var error: String?

    private var people: [Person] { app.me?.blockedPeople ?? [] }
    private var communities: [Community] { app.me?.blockedCommunities ?? [] }
    private var instances: [BlockedInstance] { app.me?.blockedInstances ?? [] }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $kind) {
                    Text("People").tag(Kind.people)
                    Text("Communities").tag(Kind.communities)
                    Text("Instances").tag(Kind.instances)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            switch kind {
            case .people:
                if people.isEmpty {
                    empty("No blocked people", image: "person.crop.circle.badge.xmark")
                }
                ForEach(people) { person in
                    HStack(spacing: 12) {
                        AvatarView(url: person.avatarURL, name: person.name, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.displayName ?? person.name).lineLimit(1)
                            Text("u/\(person.fullName)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        unblockButton(key: "p\(person.id)") { try await app.unblock(person) }
                    }
                }
            case .communities:
                if communities.isEmpty {
                    empty("No blocked communities", image: "nosign")
                }
                ForEach(communities) { community in
                    HStack {
                        CommunityRow(community: community)
                        Spacer()
                        unblockButton(key: "c\(community.id)") { try await app.unblock(community) }
                    }
                }
            case .instances:
                if instances.isEmpty {
                    empty("No blocked instances", image: "server.rack")
                }
                ForEach(instances) { instance in
                    HStack(spacing: 12) {
                        AvatarView(url: nil, name: instance.host, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: instance.host).lineLimit(1)
                            Text(scope(of: instance)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        unblockButton(key: "i\(instance.id)") { try await app.unblock(instance) }
                    }
                }
            }
        }
        .navigationTitle("Blocked")
        .navigationBarTitleDisplayMode(.inline)
        // Blocks made on the website or another app show up too.
        .refreshable { await app.refreshSession() }
        .alert("Couldn't unblock", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func scope(of instance: BlockedInstance) -> LocalizedStringKey {
        switch (instance.hidesCommunities, instance.hidesPeople) {
        case (true, true): "Communities and people"
        case (false, true): "People"
        default: "Communities"
        }
    }

    private func empty(_ title: LocalizedStringKey, image: String) -> some View {
        ContentUnavailableView(title, systemImage: image, description: Text("What you block shows up here, so you can undo it."))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func unblockButton(key: String, action: @escaping () async throws -> Void) -> some View {
        Button {
            working.insert(key)
            Task {
                do { try await action() } catch { self.error = error.localizedDescription }
                working.remove(key)
            }
        } label: {
            if working.contains(key) {
                ProgressView().frame(width: 72)
            } else {
                Text("Unblock").frame(width: 72)
            }
        }
        .buttonStyle(.bordered)
        .disabled(working.contains(key))
    }
}
