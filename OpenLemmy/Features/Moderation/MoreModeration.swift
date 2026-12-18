import SwiftUI
import OpenLemmyKit

// MARK: Votes

/// Who voted on a post or a comment. Only moderators of the community and admins can see it.
struct VotesSheet: View {
    let target: RemovalTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model = PagedListModel<VoteRecord> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var showsDownvotesOnly = false

    private var shown: [VoteRecord] {
        showsDownvotesOnly ? model.items.filter { !$0.isUpvote } : model.items
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Show", selection: $showsDownvotesOnly) {
                    Text("All votes").tag(false)
                    Text("Downvotes").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                ForEach(shown) { vote in
                    HStack(spacing: 10) {
                        PersonAvatarView(person: vote.voter, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(vote.voter.shownName)
                            Text(verbatim: "u/\(vote.voter.fullName)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if vote.voter.isBannedFromCommunity {
                            Text("Banned").font(.caption.bold()).foregroundStyle(.red)
                        }
                        Image(systemName: vote.isUpvote ? "arrowshape.up.fill" : "arrowshape.down.fill")
                            .foregroundStyle(vote.isUpvote ? Color.upvote : Color.downvote)
                            .accessibilityLabel(vote.isUpvote ? "Upvote" : "Downvote")
                    }
                    .accessibilityElement(children: .combine)
                    .task { await model.loadMoreIfNeeded(current: vote, using: app.client) }
                }

                PagedListFooter(model: model, emptyTitle: "No votes", emptyImage: "arrow.up.arrow.down")
            }
            .listStyle(.plain)
            .navigationTitle("Votes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                model.loader = { [target] client, cursor in
                    switch target {
                    case let .post(post): try await client.votes(postID: post.id, cursor: cursor)
                    case let .comment(comment): try await client.votes(commentID: comment.id, cursor: cursor)
                    }
                }
                await model.reload(using: app.client)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: Warnings

/// Sends the author a warning about a post or comment, without removing it (Lemmy 1.0 and later).
struct WarnSheet: View {
    let target: RemovalTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?

    private var trimmed: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "u/\(target.author.fullName)").font(.caption).foregroundStyle(.secondary)
                        if !target.preview.isEmpty { Text(target.preview).font(.subheadline).lineLimit(4) }
                    }
                }
                Section {
                    TextField("What should they change?", text: $reason, axis: .vertical)
                        .lineLimit(3...8)
                        .onChange(of: reason) { _, new in
                            if new.count > ModerationLimits.reason { reason = String(new.prefix(ModerationLimits.reason)) }
                        }
                } footer: {
                    Text("The warning is sent to them and goes into the public moderation log. What they wrote stays up.")
                }
            }
            .navigationTitle("Warn author")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Send") { send() }.disabled(trimmed.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .alert("Couldn't send the warning", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        let why = trimmed
        Task {
            defer { isSending = false }
            do {
                switch target {
                case let .post(post): try await client.warn(postID: post.id, reason: why)
                case let .comment(comment): try await client.warn(commentID: comment.id, reason: why)
                }
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: Editing someone's post

/// Changes another person's post as a moderator: its tags and its NSFW mark (Lemmy 1.0 and later).
struct ModeratorEditSheet: View {
    let post: Post

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var isNSFW = false
    @State private var chosen: Set<Int> = []
    @State private var available: [PostTag]?
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(post.title).font(.subheadline).lineLimit(3)
                }
                Section {
                    Toggle("NSFW", isOn: $isNSFW)
                } footer: {
                    Text("Marks the post as not safe for work, so the app blurs it for people who asked for that.")
                }
                Section("Tags") {
                    if let available {
                        if available.isEmpty {
                            Text("This community has no post tags yet. Make them in Moderator tools.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(available) { tag in
                            Button {
                                if chosen.contains(tag.id) { chosen.remove(tag.id) } else { chosen.insert(tag.id) }
                            } label: {
                                HStack {
                                    Circle().fill(tag.tint).frame(width: 10, height: 10)
                                    Text(tag.shownName)
                                    Spacer()
                                    if chosen.contains(tag.id) {
                                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .tint(.primary)
                            .accessibilityAddTraits(chosen.contains(tag.id) ? .isSelected : [])
                        }
                    } else {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
            }
            .navigationTitle("Edit tags and NSFW")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Save") { save() }.disabled(available == nil)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
            .task {
                isNSFW = post.isNSFW
                chosen = Set(post.tags.map(\.id))
                guard let client = app.client else { return }
                do {
                    available = try await client.community(id: post.community.id).tags
                } catch {
                    self.error = error.localizedDescription
                    available = post.tags
                }
            }
        }
    }

    private func save() {
        guard let client = app.client else { return }
        isSending = true
        // Keep the order the community gave its tags.
        let ids = (available ?? []).map(\.id).filter(chosen.contains)
        Task {
            defer { isSending = false }
            do {
                home.postChanged(try await client.moderatorEdit(postID: post.id, isNSFW: isNSFW, tagIDs: ids))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: Post tags

/// The tags a community's posts can carry, to make, change or delete (Lemmy 1.0 and later).
struct PostTagsView: View {
    let community: Community

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var tags: [PostTag] = []
    @State private var hasLoaded = false
    @State private var editing: TagEditor.Target?
    @State private var deleting: PostTag?
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(tags) { tag in
                    Button { editing = .edit(tag) } label: {
                        HStack(spacing: 10) {
                            Circle().fill(tag.tint).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 1) {
                                // Color.primary: a plain `.primary` in a button label takes the tint.
                                Text(tag.shownName).foregroundStyle(Color.primary)
                                if let summary = tag.summary {
                                    Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = tag }
                    }
                }
                if !hasLoaded { HStack { Spacer(); ProgressView(); Spacer() } }
                if hasLoaded && tags.isEmpty {
                    Text("No tags yet.").foregroundStyle(.secondary)
                }
            } footer: {
                Text("Posts can carry these, and people can filter the community's posts by them. Moderators can change the tags of any post from its menu.")
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { ProgressView() } }
        .navigationTitle("Post tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New tag", systemImage: "plus") { editing = .new }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $editing) { target in
            TagEditor(target: target, communityID: community.id) { _ in
                home.communityChanged()
                Task { await load() }
            }
        }
        .confirmationDialog(
            "Delete this tag?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { tag in
            Button("Delete \(tag.shownName)", role: .destructive) { delete(tag) }
        } message: { _ in
            Text("Posts lose this tag, and people can no longer pick it.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        do {
            tags = try await client.community(id: community.id).tags
        } catch {
            self.error = error.localizedDescription
        }
        hasLoaded = true
    }

    private func delete(_ tag: PostTag) {
        guard let client = app.client else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await client.deleteTag(id: tag.id, true)
                tags.removeAll { $0.id == tag.id }
                home.communityChanged()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Makes a post tag, or changes one.
struct TagEditor: View {
    enum Target: Identifiable {
        case new
        case edit(PostTag)

        var id: String {
            switch self {
            case .new: "new"
            case let .edit(tag): "tag-\(tag.id)"
            }
        }
    }

    let target: Target
    let communityID: Int
    let onSave: (PostTag) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TagDraft()
    @State private var isSending = false
    @State private var error: String?

    private var isNew: Bool { if case .new = target { true } else { false } }
    private var preview: PostTag {
        PostTag(id: 0, name: draft.name, displayName: draft.displayName, color: String(format: "color%02d", draft.colorIndex))
    }
    private var canSave: Bool {
        TagDraft.isValidName(draft.name) && draft.summary.count <= TagDraft.maxSummaryLength
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        // Not rewritten while typing: changing the text under the cursor drops keystrokes.
                        .disabled(!isNew)
                } footer: {
                    if isNew {
                        Text("Small letters, digits and _, 3 to 20 of them. It is part of the tag's address and can't be changed later.")
                            .foregroundStyle(draft.name.isEmpty || TagDraft.isValidName(draft.name) ? Color.secondary : Color.red)
                    } else {
                        Text("The name can't be changed.")
                    }
                }
                Section {
                    TextField("Label (optional)", text: $draft.displayName)
                    TextField("What it is for (optional)", text: $draft.summary, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    Text("People see the label instead of the name. \(draft.summary.count)/\(TagDraft.maxSummaryLength)")
                        .foregroundStyle(draft.summary.count > TagDraft.maxSummaryLength ? Color.red : Color.secondary)
                }
                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(1...10, id: \.self) { index in
                            let tag = PostTag(id: 0, name: "", color: String(format: "color%02d", index))
                            Button { draft.colorIndex = index } label: {
                                Circle()
                                    .fill(tag.tint)
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if draft.colorIndex == index {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Color \(index)"))
                            .accessibilityAddTraits(draft.colorIndex == index ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                if !draft.name.isEmpty {
                    Section("Preview") { PostTagList(tags: [preview]) }
                }
            }
            .navigationTitle(isNew ? "New tag" : "Edit tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(isNew ? "Create" : "Save") { save() }.disabled(!canSave)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .alert("Couldn't save the tag", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
            .onAppear {
                if case let .edit(tag) = target { draft = TagDraft(tag) }
            }
        }
    }

    private func save() {
        guard let client = app.client else { return }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                let saved = switch target {
                case .new: try await client.createTag(communityID: communityID, draft)
                case let .edit(tag): try await client.editTag(id: tag.id, draft)
                }
                onSave(saved)
                dismiss()
            } catch {
                self.error = (error as? LemmyError)?.isAlreadyTaken == true
                    ? String(localized: "This community already has a tag with this name.")
                    : error.localizedDescription
            }
        }
    }
}

// MARK: Join requests

/// People asking to join the private communities you moderate (Lemmy 1.0 and later).
struct JoinRequestsView: View {
    @Environment(AppModel.self) private var app
    @State private var waitingOnly = true
    @State private var model = PagedListModel<PendingFollower> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var working: Set<String> = []
    @State private var error: String?

    var body: some View {
        List {
            Picker("Show", selection: $waitingOnly) {
                Text("Waiting").tag(true)
                Text("All requests").tag(false)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            ForEach(model.items) { request in
                row(request)
                    .task { await model.loadMoreIfNeeded(current: request, using: app.client) }
            }

            PagedListFooter(
                model: model, emptyTitle: waitingOnly ? "Nobody waiting" : "No requests", emptyImage: "person.badge.clock",
                emptyMessage: "People who ask to join a private community you moderate show up here.")
        }
        .listStyle(.plain)
        .navigationTitle("Join requests")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: waitingOnly) { [waitingOnly] in
            model.loader = { client, cursor in try await client.pendingFollowers(waitingOnly: waitingOnly, cursor: cursor) }
            await reload()
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ request: PendingFollower) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: HomeRoute.person(request.person)) {
                HStack(spacing: 10) {
                    PersonAvatarView(person: request.person, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(request.person.shownName)
                        Text(verbatim: "u/\(request.person.fullName)").font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: "c/\(request.community.name)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if request.isNewInstance, request.state == .waiting {
                Label("Nobody from their instance is in this community yet. Approving them sends its posts to that instance too.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack {
                switch request.state {
                case .waiting:
                    if working.contains(request.id) {
                        ProgressView()
                    } else {
                        Button("Approve") { decide(request, true) }.buttonStyle(.borderedProminent)
                        Button("Deny", role: .destructive) { decide(request, false) }.buttonStyle(.bordered)
                    }
                case .approved:
                    Label("Approved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .denied:
                    Label("Denied", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }

    private func reload() async {
        await model.reload(using: app.client)
        await app.refreshReportCount()
    }

    private func decide(_ request: PendingFollower, _ approved: Bool) {
        guard let client = app.client else { return }
        working.insert(request.id)
        Task {
            defer { working.remove(request.id) }
            do {
                try await client.approve(followerID: request.person.id, communityID: request.community.id, approved)
                var changed = request
                changed.state = approved ? .approved : .denied
                model.replace(changed)
                await app.refreshReportCount()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
