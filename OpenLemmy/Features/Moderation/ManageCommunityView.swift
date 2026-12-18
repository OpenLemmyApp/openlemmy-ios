import SwiftUI
import OpenLemmyKit

/// Everything a moderator does for a whole community.
struct ManageCommunityView: View {
    let community: Community

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var details: CommunityDetails?
    @State private var loadError: String?
    @State private var isEditing = false
    @State private var isPickingBan = false
    @State private var isPickingUnban = false
    @State private var banning: BanTarget?
    @State private var isConfirmingDelete = false
    @State private var isWorking = false
    @State private var error: String?

    private var shown: Community { details?.community ?? community }

    /// The moderator who has been one the longest, and admins, decide about the community itself.
    private var isInCharge: Bool {
        app.me?.isAdmin == true || details?.moderators.first.map(app.isMe) == true
    }

    var body: some View {
        List {
            if let details {
                Section {
                    NavigationLink(value: HomeRoute.reports(shown)) { Label("Reports", systemImage: "flag") }
                    NavigationLink(value: HomeRoute.modlog(shown)) {
                        Label("Moderation log", systemImage: "list.bullet.rectangle")
                    }
                }
                Section {
                    Button { isPickingBan = true } label: {
                        Label("Ban somebody", systemImage: "person.crop.circle.badge.xmark")
                    }
                    Button { isPickingUnban = true } label: {
                        Label("Unban somebody", systemImage: "person.crop.circle.badge.checkmark")
                    }
                } footer: {
                    Text("Lemmy has no list of banned people. The moderation log shows who was banned.")
                }
                .tint(.primary)
                Section {
                    Button { isEditing = true } label: { Label("Edit community", systemImage: "pencil") }
                        .tint(.primary)
                    NavigationLink(value: HomeRoute.moderators(shown)) {
                        Label("Moderators", systemImage: "shield")
                            .badge(details.moderators.count)
                    }
                    if app.client?.hasLemmy1Moderation == true {
                        NavigationLink(value: HomeRoute.postTags(shown)) {
                            Label("Post tags", systemImage: "tag")
                                .badge(details.tags.count)
                        }
                        if details.draft.visibility == .private {
                            NavigationLink(value: HomeRoute.joinRequests) {
                                Label("Join requests", systemImage: "person.badge.clock")
                                    .badge(app.moderationCounts.pendingFollowers)
                            }
                        }
                    }
                }
                if details.isRemoved {
                    Section {
                        Label("Admins of the instance removed this community.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                if isInCharge {
                    Section {
                        if details.isDeleted {
                            Button("Bring community back", systemImage: "arrow.uturn.backward") { setDeleted(false) }
                        } else {
                            Button("Delete community", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                                .confirmationDialog(
                                    "Delete c/\(shown.name)?", isPresented: $isConfirmingDelete, titleVisibility: .visible
                                ) {
                                    Button("Delete community", role: .destructive) { setDeleted(true) }
                                } message: {
                                    Text("Nobody can open it or post in it any more. You can bring it back from here.")
                                }
                        }
                    } footer: {
                        if details.isDeleted { Text("This community is deleted. Only its moderators still see it.") }
                    }
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load this community", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { ProgressView() } }
        .navigationTitle("c/\(shown.name)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            // Back here after you stopped moderating: there is nothing left to manage.
            if details != nil, !app.canModerate(community) { return dismiss() }
            await load()
        }
        .sheet(isPresented: $isEditing) {
            CommunityEditor(editing: details) { _ in
                home.communityChanged()
                Task { await load() }
            }
        }
        .sheet(isPresented: $isPickingBan) {
            PersonPicker(title: "Ban somebody") { banning = BanTarget(person: $0, community: shown) }
        }
        .sheet(isPresented: $isPickingUnban) {
            PersonPicker(title: "Unban somebody") { banning = BanTarget(person: $0, community: shown, bans: false) }
        }
        .sheet(item: $banning) { BanSheet(target: $0) }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            details = try await client.community(id: community.id)
        } catch {
            if details == nil { loadError = error.localizedDescription }
        }
    }

    private func setDeleted(_ deleted: Bool) {
        guard let client = app.client else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await client.deleteCommunity(id: community.id, deleted)
                details?.isDeleted = deleted
                home.communityChanged()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Who moderates a community, the highest first. Lemmy ranks them by how long they have
/// been moderators; each one can only act on those below.
struct ModeratorsView: View {
    let community: Community

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var moderators: [Person] = []
    @State private var hasLoaded = false
    @State private var isAdding = false
    @State private var asking: Question?
    @State private var isWorking = false
    @State private var error: String?

    private struct Question: Identifiable {
        enum Kind { case remove, leave, handOver }
        let kind: Kind
        let person: Person
        var id: Int { person.id }
    }

    private var myRank: Int? { moderators.firstIndex(where: app.isMe) }
    private var isAdmin: Bool { app.me?.isAdmin == true }

    var body: some View {
        List {
            Section {
                ForEach(Array(moderators.enumerated()), id: \.element.id) { rank, person in
                    HStack {
                        NavigationLink(value: HomeRoute.person(person)) {
                            HStack(spacing: 10) {
                                PersonAvatarView(person: person, size: 32)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(person.shownName)
                                    Text(verbatim: "u/\(person.fullName)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if rank == 0 { Text("Top").font(.caption.bold()).foregroundStyle(.green) }
                            }
                        }
                        menu(for: person, rank: rank)
                    }
                }
                if !hasLoaded { HStack { Spacer(); ProgressView(); Spacer() } }
            } footer: {
                if hasLoaded { Text("Moderators can only remove those below them.") }
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { ProgressView() } }
        .navigationTitle("Moderators")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add moderator", systemImage: "plus") { isAdding = true }.disabled(!hasLoaded)
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .onChange(of: app.canModerate(community)) { _, can in if !can { dismiss() } }
        .sheet(isPresented: $isAdding) {
            PersonPicker(
                title: "Add moderator",
                footer: "Whoever you pick becomes a moderator right away, without being asked. They can remove posts and comments, ban people and edit the community.",
                excluded: Set(moderators.map(\.id))
            ) { person in change(person, true) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder
    private func menu(for person: Person, rank: Int) -> some View {
        let isMe = app.isMe(person)
        let isBelow = isAdmin || myRank.map { $0 < rank } == true
        if isMe || isBelow {
            Menu {
                if !isMe, isAdmin || myRank == 0, rank > 0 {
                    Button("Make top moderator", systemImage: "crown") { asking = Question(kind: .handOver, person: person) }
                }
                if isMe {
                    Button("Stop moderating", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        asking = Question(kind: .leave, person: person)
                    }
                } else {
                    Button("Remove as moderator", systemImage: "shield.slash", role: .destructive) {
                        asking = Question(kind: .remove, person: person)
                    }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.secondary)
            .accessibilityLabel("More actions")
            // Asked from the button, so on iOS 26 the question opens beside it.
            .confirmationDialog(
                title(of: asking),
                isPresented: Binding(get: { asking?.person.id == person.id }, set: { if !$0 { asking = nil } }),
                titleVisibility: .visible, presenting: asking
            ) { question in
                switch question.kind {
                case .remove: Button("Remove", role: .destructive) { change(person, false) }
                case .leave: Button("Stop moderating", role: .destructive) { change(person, false) }
                case .handOver: Button("Make top moderator", role: .destructive) { handOver(to: person) }
                }
            } message: { question in
                switch question.kind {
                case .remove: Text("You can add them again later, below the others.")
                case .leave: Text("Only another moderator can make you one again.")
                case .handOver: Text("They can then remove you as a moderator and delete the community. You can't undo this yourself.")
                }
            }
        }
    }

    private func title(of question: Question?) -> String {
        guard let question else { return "" }
        return switch question.kind {
        case .remove: String(localized: "Remove u/\(question.person.name) as moderator?")
        case .leave: String(localized: "Stop moderating c/\(community.name)?")
        case .handOver: String(localized: "Make u/\(question.person.name) the top moderator?")
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        do {
            moderators = try await client.community(id: community.id).moderators
            hasLoaded = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func change(_ person: Person, _ added: Bool) {
        run { client in
            moderators = try await client.setModerator(personID: person.id, communityID: community.id, added)
            // Your menus follow whether you still moderate here.
            if app.isMe(person) { await app.refreshSession() }
        }
    }

    private func handOver(to person: Person) {
        run { client in
            try await client.transferCommunity(id: community.id, to: person.id)
            await load()
        }
    }

    private func run(_ work: @escaping (any LemmyClient) async throws -> Void) {
        guard let client = app.client else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work(client)
                home.communityChanged()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Finds one person by name or address.
struct PersonPicker: View {
    let title: LocalizedStringKey
    var footer: LocalizedStringKey? = nil
    var excluded: Set<Int> = []
    let onPick: (Person) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Person] = []
    @State private var isSearching = false
    @State private var error: String?

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isSearching {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error {
                        Text(error).foregroundStyle(.secondary)
                    } else if term.count < 2 {
                        Text("Search for a name or an address like name@instance.").foregroundStyle(.secondary)
                    } else if results.isEmpty {
                        Text("Nobody found.").foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { person in
                            Button {
                                onPick(person)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    PersonAvatarView(person: person, size: 32)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(person.shownName)
                                        Text(verbatim: "u/\(person.fullName)").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .tint(.primary)
                        }
                    }
                } footer: {
                    if let footer { Text(footer) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search people")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: term) { [term] in await search(term) }
        }
    }

    private func search(_ term: String) async {
        error = nil
        guard term.count >= 2, let client = app.client else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(350))
        // A newer search owns the spinner now.
        guard !Task.isCancelled else { return }
        do {
            let found = try await client.searchPeople(term, limit: 20)
            guard !Task.isCancelled else { return }
            results = found.filter { !app.isMe($0) && !excluded.contains($0.id) }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        isSearching = false
    }
}
