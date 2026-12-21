import SwiftUI
import OpenLemmyKit

/// A post in the feed: community, title, media and the vote bar, laid out like a Reddit card.
struct PostCard: View {
    let post: Post
    let blurNSFW: Bool
    var showsBody = false
    let onVote: (Vote) -> Void
    let onSave: () -> Void
    /// In a list: a tap on the picture or video opens it big (a tap elsewhere opens the post).
    var onOpenMedia: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // On the post's own page its toolbar already offers edit and delete.
            PostHeader(post: post, onSave: onSave, offersOwnerActions: !showsBody)

            Text(post.title)
                .font(.headline)
                .foregroundStyle(post.isRead && !showsBody ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)

            if !post.tags.isEmpty {
                PostTagList(tags: post.tags)
            }

            if post.needsNSFWGuard || post.isFeaturedInCommunity || post.isLocked || post.isRemoved {
                PostFlags(post: post)
            }

            // On the post's page the body shows its own pictures; in the feed a text post
            // shows its first picture like an image post.
            PostMediaView(post: post, blurNSFW: blurNSFW && post.needsNSFWGuard,
                          media: showsBody ? post.media : post.feedMedia, onOpen: onOpenMedia)

            if showsBody, let body = post.body {
                MarkdownView(body)
                    .textSelection(.enabled)
            } else if let body = post.body, post.url == nil {
                let preview = body.markdownPreview
                if !preview.isEmpty {
                    Text(preview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }

            PostActionBar(post: post, onVote: onVote, onSave: onSave)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) {
            // A thin, faint line between posts, edge to edge.
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
                .opacity(showsBody ? 0 : 1)
        }
        .contentShape(Rectangle())
    }
}

struct PostHeader: View {
    @Environment(\.openRoute) private var openRoute
    @Environment(\.shownCommunityID) private var shownCommunityID
    let post: Post
    var onSave: (() -> Void)?
    var offersOwnerActions = true
    /// Off on the post's own page, where the "…" sits in the top bar.
    var showsMenu = true

    /// On the community's own page the name leads nowhere new.
    private var opensCommunity: Bool { shownCommunityID != post.community.id }

    var body: some View {
        HStack(spacing: 8) {
            Button { openRoute(.community(post.community)) } label: {
                AvatarView(url: post.community.iconURL, name: post.community.name, size: 22)
            }
            .buttonStyle(.borderless)
            .allowsHitTesting(opensCommunity)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Button { openRoute(.community(post.community)) } label: {
                    Text("c/\(post.community.name)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderless)
                .tint(.primary)
                .allowsHitTesting(opensCommunity)
                .accessibilityHint(opensCommunity ? "Opens the community" : "")
                HStack(spacing: 4) {
                    Button(post.creator.shownName) { openRoute(.person(post.creator)) }
                        .buttonStyle(.borderless)
                        .tint(.secondary)
                        .accessibilityHint("Opens the profile")
                    if post.creator.isModerator {
                        Image(systemName: "shield.fill").foregroundStyle(.green)
                    }
                    if post.creator.isAdmin {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.red)
                    }
                    if post.creator.isBot {
                        Image(systemName: "cpu")
                    }
                    NoteMark(person: post.creator)
                    Text("·")
                    Text(post.published.shortAge)
                    if let host = post.community.host, !post.community.isLocal {
                        Text("·")
                        Text(host)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if showsMenu {
                PostMenu(post: post, onSave: onSave, offersOwnerActions: offersOwnerActions)
            }
        }
    }
}

struct PostFlags: View {
    let post: Post

    var body: some View {
        HStack(spacing: 6) {
            if post.isRemoved {
                tag("Removed", color: .red)
            }
            if post.needsNSFWGuard {
                tag("NSFW", color: .red)
            }
            if post.isFeaturedInCommunity {
                tag("Pinned", color: .green)
            }
            if post.isLocked {
                tag("Locked", color: .orange)
            }
        }
    }

    private func tag(_ text: LocalizedStringKey, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}

struct PostMediaView: View {
    let post: Post
    let blurNSFW: Bool
    var media: PostMedia?
    /// On the post's own page: pictures run from edge to edge, square-cornered and as
    /// tall as the room given.
    var edgeToEdge = false
    /// On the post's page a tap on the picture opens it full screen (in the feed a tap
    /// opens the post).
    var opensFullScreen = false
    /// In a list: a tap on the picture (or a video's still) opens it big.
    var onOpen: (() -> Void)? = nil

    @State private var revealed = false
    @AppStorage(VideoHostPrefs.redGifsKey) private var redGifs = false
    @Environment(\.openURL) private var openURL
    @Environment(\.imageOpener) private var imageOpener
    @Environment(AppModel.self) private var app

    var body: some View {
        switch media ?? post.media {
        case .none:
            EmptyView()
        case let .image(url):
            guarded { image(url) }
        case let .video(url):
            guarded {
                // The content type is about the post's link, not an embedded video.
                if VideoStore.canPlay(url, contentType: url == post.url ? post.urlContentType : nil) {
                    InlineVideoView(url: url, thumbnail: post.thumbnailURL, aspectRatio: post.imageSize.map { CGFloat($0.aspectRatio) },
                                    onOpen: onOpen)
                } else {
                    linkCard(url: url, thumbnail: post.thumbnailURL, systemImage: "play.rectangle.fill")
                }
            }
        case let .link(url, thumbnail):
            if redGifs, app.me?.showNSFW == true, let id = RedGifs.videoID(in: url) {
                // Only when turned on in the NSFW settings, for an account that shows
                // NSFW: it contacts RedGifs.
                guarded {
                    InlineVideoView(url: url, thumbnail: thumbnail, aspectRatio: post.imageSize.map { CGFloat($0.aspectRatio) },
                                    findFile: { try await RedGifs.shared.videoFile(id: id) }, onOpen: onOpen)
                }
            } else {
                guarded { linkCard(url: url, thumbnail: thumbnail, systemImage: "link") }
            }
        }
    }

    @ViewBuilder
    private func guarded(@ViewBuilder _ content: () -> some View) -> some View {
        if blurNSFW && !revealed {
            content()
                .blur(radius: 30)
                .clipped()
                .overlay {
                    Button {
                        withAnimation { revealed = true }
                    } label: {
                        Label("Sensitive content. Tap to show", systemImage: "eye.slash")
                            .font(.subheadline.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.borderless)
                }
                .allowsHitTesting(true)
        } else {
            content()
        }
    }

    private func image(_ url: URL) -> some View {
        RemoteImage(url: url, maxSize: 700, animated: app.display.playsAnimations) { phase in
            switch phase {
            case let .success(image):
                // A blurred picture is shown first, by its own button.
                if opensFullScreen, !(blurNSFW && !revealed) {
                    image.resizable().scaledToFit()
                        .opensFullScreen(url, altText: post.altText ?? post.title, opener: imageOpener)
                } else if let onOpen, !(blurNSFW && !revealed) {
                    image.resizable().scaledToFit()
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onOpen)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens the picture big")
                } else {
                    image.resizable().scaledToFit()
                }
            case .failure:
                linkCard(url: url, thumbnail: nil, systemImage: "photo")
            default:
                Rectangle().fill(Color(.secondarySystemBackground))
                    .aspectRatio(post.imageSize?.aspectRatio ?? 4 / 3, contentMode: .fit)
                    .overlay { ProgressView() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: edgeToEdge ? .infinity : 520)
        .clipShape(RoundedRectangle(cornerRadius: edgeToEdge ? 0 : 12))
        .accessibilityLabel(post.altText ?? post.title)
    }

    private func linkCard(url: URL, thumbnail: URL?, systemImage: String) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(post.embedTitle ?? url.host() ?? url.absoluteString)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Label(url.host() ?? url.absoluteString, systemImage: systemImage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let thumbnail {
                    RemoteImage(url: thumbnail, maxSize: 72) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color(.tertiarySystemBackground)
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(10)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.primary)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, edgeToEdge ? 16 : 0)
    }
}

struct PostActionBar: View {
    let post: Post
    let onVote: (Vote) -> Void
    let onSave: () -> Void
    /// On the post's own page the comments open over it; elsewhere `openComments` from
    /// the environment opens them.
    var onComments: (() -> Void)?

    @Environment(\.openComments) private var openComments

    var body: some View {
        HStack(spacing: 10) {
            VoteControl(score: post.score, vote: post.myVote, onVote: onVote)

            Button {
                if let onComments { onComments() } else { openComments?(post) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left")
                    Text(post.commentCount.compact)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .actionPill()
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(post.commentCount) comments")
            .accessibilityHint("Opens the comments")
            .accessibilityAddTraits(.isButton)

            Spacer(minLength: 0)

            // Save and share share one pill, split by a faint line like the vote pill.
            HStack(spacing: 6) {
                Button(action: onSave) {
                    Image(systemName: post.isSaved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(post.isSaved ? Color.accentColor : .secondary)
                        .frame(minWidth: 24)
                }
                .accessibilityLabel(post.isSaved ? "Unsave" : "Save")

                if let link = post.apID {
                    PillDivider()
                    ShareLink(item: link) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 24)
                    }
                    .tint(.secondary)
                    .accessibilityLabel("Share")
                }
            }
            .buttonStyle(.borderless)
            .actionPill()
        }
    }
}

/// The faint line between the two halves of a pill.
struct PillDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 16)
            .padding(.horizontal, 2)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The rounded grey pill the post's buttons sit in, all the same height.
    func actionPill() -> some View {
        padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Color(.secondarySystemBackground), in: Capsule())
    }
}

extension EnvironmentValues {
    /// Opens a post's comments over the current screen. Set by `commentsSheet()`.
    @Entry var openComments: ((Post) -> Void)?
}

struct VoteControl: View {
    let score: Int
    let vote: Vote
    let onVote: (Vote) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            Button { onVote(.up) } label: {
                Image(systemName: vote == .up ? "arrowshape.up.fill" : "arrowshape.up")
                    .foregroundStyle(vote == .up ? Color.upvote : .secondary)
            }
            .accessibilityLabel("Upvote")

            if app.showsScores {
                Text(score.compact)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(vote == .up ? Color.upvote : vote == .down ? Color.downvote : .primary)
                    .contentTransition(.numericText(value: Double(score)))
            }

            // One pill, split like Reddit's: up and score on one side, down on the other.
            PillDivider()

            Button { onVote(.down) } label: {
                Image(systemName: vote == .down ? "arrowshape.down.fill" : "arrowshape.down")
                    .foregroundStyle(vote == .down ? Color.downvote : .secondary)
            }
            .accessibilityLabel("Downvote")
        }
        .buttonStyle(.borderless)
        .actionPill()
        .sensoryFeedback(.selection, trigger: vote)
    }
}

extension Color {
    static let upvote = Color.orange
    static let downvote = Color.indigo
}

