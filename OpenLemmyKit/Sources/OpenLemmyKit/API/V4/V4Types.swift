import Foundation

// Wire types for Lemmy API v4 (Lemmy 1.0). Compared with v3:
// - timestamps end in `_at`, `actor_id` became `ap_id`
// - counts live on the post/comment/community objects themselves
// - the viewer's state (vote, saved, read) moved into `*_actions` objects
// - lists come back as `{ items, next_page, prev_page }`
// - enums are snake_case (`all`, `most_comments`)

enum V4 {
    struct Person: Decodable {
        let id: Int
        let name: String
        let display_name: String?
        let avatar: String?
        let ap_id: String?
        let local: Bool?
        let bot_account: Bool?
        let bio: String?
        let banner: String?
        let published_at: Date?
        let matrix_user_id: String?
        let post_count: Int?
        let comment_count: Int?
        let instance_id: Int?

        var model: OpenLemmyKit.Person {
            .init(
                id: id, name: name, displayName: display_name.nilIfBlank,
                avatarURL: avatar.nonEmptyURL, actorID: ap_id.nonEmptyURL,
                isLocal: local ?? false, isBot: bot_account ?? false,
                instanceID: instance_id
            )
        }
    }

    struct Community: Decodable {
        let id: Int
        let name: String
        let title: String?
        let summary: String?
        let sidebar: String?
        let icon: String?
        let banner: String?
        let ap_id: String?
        let nsfw: Bool?
        let local: Bool?
        let subscribers: Int?
        let subscribers_local: Int?
        let posts: Int?
        let comments: Int?
        let users_active_day: Int?
        let users_active_week: Int?
        let users_active_month: Int?
        let users_active_half_year: Int?
        let published_at: Date?
        let posting_restricted_to_mods: Bool?
        let deleted: Bool?
        let removed: Bool?
        let instance_id: Int?
        let visibility: String?

        var model: OpenLemmyKit.Community {
            var community = OpenLemmyKit.Community(
                id: id, name: name, title: title.nilIfBlank ?? name,
                summary: summary.nilIfBlank ?? sidebar.nilIfBlank,
                iconURL: icon.nonEmptyURL, bannerURL: banner.nonEmptyURL,
                actorID: ap_id.nonEmptyURL, isNSFW: nsfw ?? false, isLocal: local ?? false,
                subscribers: subscribers, instanceID: instance_id
            )
            community.isRemoved = removed ?? false
            return community
        }
    }

    struct Post: Decodable {
        let id: Int
        let name: String
        let url: String?
        let body: String?
        let published_at: Date
        let updated_at: Date?
        let nsfw: Bool?
        let locked: Bool?
        let removed: Bool?
        let deleted: Bool?
        let thumbnail_url: String?
        let embed_title: String?
        let embed_description: String?
        let embed_video_url: String?
        let ap_id: String?
        let url_content_type: String?
        let alt_text: String?
        let featured_community: Bool?
        let featured_local: Bool?
        let comments: Int?
        let score: Int?
        let upvotes: Int?
        let downvotes: Int?
    }

    struct PostActions: Decodable {
        let read_at: Date?
        let saved_at: Date?
        let hidden_at: Date?
        let read_comments_amount: Int?
        let vote_is_upvote: Bool?
        let notifications: String?
    }

    struct CommunityActions: Decodable {
        let followed_at: Date?
        let follow_state: String?
        let blocked_at: Date?
        let received_ban_at: Date?
        let notifications: String?
    }

    struct ImageDetails: Decodable {
        let width: Int?
        let height: Int?
    }

    struct PostView: Decodable {
        let post: Post
        let creator: Person
        let community: Community
        let image_details: ImageDetails?
        let post_actions: PostActions?
        let community_actions: CommunityActions?
        let person_actions: PersonActions?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?
        let tags: [Tag]?

        var model: OpenLemmyKit.Post {
            var creator = creator.model
            creator.isAdmin = creator_is_admin ?? false
            creator.isModerator = creator_is_moderator ?? false
            creator.isBannedFromCommunity = creator_banned_from_community ?? false
            creator.note = person_actions?.note.nilIfBlank
            let size = image_details.flatMap { details -> ImageSize? in
                guard let w = details.width, let h = details.height, w > 0, h > 0 else { return nil }
                return ImageSize(width: w, height: h)
            }
            let commentCount = post.comments ?? 0
            let unread = post_actions?.read_comments_amount.map { max(commentCount - $0, 0) }
            return .init(
                id: post.id, title: post.name, body: post.body.nilIfBlank, url: post.url.nonEmptyURL,
                thumbnailURL: post.thumbnail_url.nonEmptyURL, imageSize: size,
                urlContentType: post.url_content_type, altText: post.alt_text.nilIfBlank,
                embedTitle: post.embed_title.nilIfBlank, embedDescription: post.embed_description.nilIfBlank,
                embedVideoURL: post.embed_video_url.nonEmptyURL, apID: post.ap_id.nonEmptyURL,
                published: post.published_at, updated: post.updated_at, isNSFW: post.nsfw ?? false,
                isLocked: post.locked ?? false, isRemoved: post.removed ?? false,
                isDeleted: post.deleted ?? false, isFeaturedInCommunity: post.featured_community ?? false,
                isFeaturedOnInstance: post.featured_local ?? false, creator: creator,
                community: community.model, score: post.score ?? 0, upvotes: post.upvotes ?? 0,
                downvotes: post.downvotes ?? 0, commentCount: commentCount, unreadComments: unread,
                myVote: Vote(isUpvote: post_actions?.vote_is_upvote),
                isSaved: post_actions?.saved_at != nil, isRead: post_actions?.read_at != nil,
                isHidden: post_actions?.hidden_at != nil,
                subscription: SubscriptionState(v4: community_actions),
                tags: (tags ?? []).filter { $0.deleted != true }.map(\.model),
                notifications: post_actions?.notifications.flatMap(PostNotifications.init) ?? .repliesAndMentions
            )
        }
    }

    struct Paged<Item: Decodable>: Decodable {
        let items: [Item]
        let next_page: String?
    }

    struct PostResponse: Decodable {
        let post_view: PostView
    }

    struct Comment: Decodable {
        let id: Int
        let post_id: Int
        let content: String
        let path: String
        let published_at: Date
        let updated_at: Date?
        let deleted: Bool?
        let removed: Bool?
        let distinguished: Bool?
        let locked: Bool?
        let ap_id: String?
        let score: Int?
        let upvotes: Int?
        let downvotes: Int?
        let child_count: Int?
    }

    struct CommentActions: Decodable {
        let saved_at: Date?
        let vote_is_upvote: Bool?
    }

    struct PostRef: Decodable {
        let id: Int
        let name: String
    }

    struct CommentView: Decodable {
        let comment: Comment
        let creator: Person
        let post: PostRef?
        let community: Community?
        let comment_actions: CommentActions?
        let person_actions: PersonActions?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?

        var model: OpenLemmyKit.Comment {
            var creator = creator.model
            creator.isAdmin = creator_is_admin ?? false
            creator.isModerator = creator_is_moderator ?? false
            creator.isBannedFromCommunity = creator_banned_from_community ?? false
            creator.note = person_actions?.note.nilIfBlank
            return .init(
                id: comment.id, postID: comment.post_id, content: comment.content,
                path: OpenLemmyKit.Comment.parsePath(comment.path), published: comment.published_at,
                updated: comment.updated_at, isDeleted: comment.deleted ?? false,
                isRemoved: comment.removed ?? false, isDistinguished: comment.distinguished ?? false,
                isLocked: comment.locked ?? false, apID: comment.ap_id.nonEmptyURL, creator: creator, score: comment.score ?? 0,
                upvotes: comment.upvotes ?? 0, downvotes: comment.downvotes ?? 0,
                childCount: comment.child_count ?? 0,
                myVote: Vote(isUpvote: comment_actions?.vote_is_upvote),
                isSaved: comment_actions?.saved_at != nil
            ).withContext(post: post?.name, community: community?.model)
        }
    }

    struct PersonDetailsResponse: Decodable {
        struct PersonView: Decodable {
            let person: Person
            let is_admin: Bool?
            let banned: Bool?
            let person_actions: PersonActions?
        }
        struct ModeratorView: Decodable { let community: Community }

        let person_view: PersonView
        let moderates: [ModeratorView]?

        var profile: PersonProfile {
            let raw = person_view.person
            var person = raw.model
            person.isAdmin = person_view.is_admin ?? false
            person.note = person_view.person_actions?.note.nilIfBlank
            return PersonProfile(
                person: person, bio: raw.bio.nilIfBlank, bannerURL: raw.banner.nonEmptyURL,
                joined: raw.published_at, postCount: raw.post_count ?? 0,
                commentCount: raw.comment_count ?? 0, isBanned: person_view.banned ?? false,
                matrixID: raw.matrix_user_id.nilIfBlank,
                moderates: (moderates ?? []).map { $0.community.model }
            )
        }
    }

    struct SaveUserSettingsBody: Encodable {
        var display_name: String?
        var bio: String?
    }

    struct CommentResponse: Decodable {
        let comment_view: CommentView
    }

    struct GetSiteResponse: Decodable {
        struct SiteView: Decodable {
            struct Site: Decodable {
                let name: String
                let summary: String?
                let description: String?
                let sidebar: String?
                let icon: String?
                let banner: String?
            }
            struct LocalSite: Decodable {
                let registration_mode: String?
                let nsfw_content_disallowed: Bool?
                let email_verification_required: Bool?
                let application_question: String?
                let users_active_month: Int?
                let oauth_registration: Bool?
            }
            let site: Site
            let local_site: LocalSite?
        }

        let site_view: SiteView
        let version: String
        let captcha_enabled: Bool?
        let oauth_providers: [PublicOAuthProvider]?

        func model(host: String) -> InstanceInfo {
            let site = site_view.site
            let local = site_view.local_site
            var info = InstanceInfo(
                host: host, name: site.name,
                summary: site.summary.nilIfBlank ?? site.description.nilIfBlank,
                sidebar: site.sidebar.nilIfBlank, iconURL: site.icon.nonEmptyURL,
                bannerURL: site.banner.nonEmptyURL, version: version, apiVersion: .v4,
                registrationMode: RegistrationMode(raw: local?.registration_mode),
                allowsNSFW: !(local?.nsfw_content_disallowed ?? false),
                captchaEnabled: captcha_enabled ?? false,
                emailVerificationRequired: local?.email_verification_required ?? false,
                applicationQuestion: local?.application_question.nilIfBlank,
                activeUsersMonth: local?.users_active_month,
                usernameLength: 2...20
            )
            info.oauthProviders = (oauth_providers ?? []).compactMap(\.model)
            info.oauthSignUpOpen = local?.oauth_registration ?? false
            return info
        }
    }

    struct MyUserInfo: Decodable {
        struct LocalUserView: Decodable {
            struct LocalUser: Decodable {
                let show_nsfw: Bool?
                let blur_nsfw: Bool?
                let admin: Bool?
                let show_avatars: Bool?
                let collapse_bot_comments: Bool?
                let animated_images_enabled: Bool?
                let show_score: Bool?
                let show_upvotes: Bool?
            }
            let person: Person
            let local_user: LocalUser?
        }
        struct CommunityRef: Decodable { let community: Community? }
        struct Instance: Decodable { let id: Int; let domain: String }

        let local_user_view: LocalUserView
        let follows: [CommunityRef]?
        let moderates: [CommunityRef]?
        let community_blocks: [Community]?
        let person_blocks: [Person]?
        let instance_communities_blocks: [Instance]?
        let instance_persons_blocks: [Instance]?

        /// One entry per instance, whichever of the two lists it is in.
        private var blockedInstances: [BlockedInstance] {
            var blocks: [BlockedInstance] = []
            for instance in instance_communities_blocks ?? [] {
                blocks.append(.init(
                    id: instance.id, host: instance.domain, hidesCommunities: true,
                    hidesPeople: false, keepsJoinedCommunities: true))
            }
            for instance in instance_persons_blocks ?? [] {
                if let index = blocks.firstIndex(where: { $0.id == instance.id }) {
                    blocks[index].hidesPeople = true
                } else {
                    blocks.append(.init(
                        id: instance.id, host: instance.domain, hidesCommunities: false,
                        hidesPeople: true, keepsJoinedCommunities: true))
                }
            }
            return blocks
        }

        var model: MyUser {
            let admin = local_user_view.local_user?.admin ?? false
            var person = local_user_view.person.model
            person.isAdmin = admin
            return MyUser(
                person: person, isAdmin: admin,
                showNSFW: local_user_view.local_user?.show_nsfw ?? false,
                blurNSFW: local_user_view.local_user?.blur_nsfw ?? true,
                follows: (follows ?? []).compactMap { $0.community?.model },
                moderates: (moderates ?? []).compactMap { $0.community?.model },
                blockedCommunities: (community_blocks ?? []).map(\.model),
                blockedPeople: (person_blocks ?? []).map(\.model),
                blockedInstances: blockedInstances,
                display: DisplayPreferences(
                    showScores: V4.showsNumbers(
                        score: local_user_view.local_user?.show_score, upvotes: local_user_view.local_user?.show_upvotes),
                    showAvatars: local_user_view.local_user?.show_avatars ?? true,
                    collapseBotComments: local_user_view.local_user?.collapse_bot_comments ?? false,
                    animatedImages: local_user_view.local_user?.animated_images_enabled)
            )
        }
    }

    struct LoginResponse: Decodable {
        let jwt: String?
        let registration_created: Bool?
        let verify_email_sent: Bool?
    }

    // Request bodies

    struct LoginBody: Encodable {
        let username_or_email: String
        let password: String
        let totp_2fa_token: String?
        let stay_logged_in: Bool
    }

    /// `is_upvote` left out removes the vote.
    struct PostLikeBody: Encodable { let post_id: Int; let is_upvote: Bool? }
    struct CommentLikeBody: Encodable { let comment_id: Int; let is_upvote: Bool? }
    struct SavePostBody: Encodable { let post_id: Int; let save: Bool }
    struct SaveCommentBody: Encodable { let comment_id: Int; let save: Bool }
    struct CreateCommentBody: Encodable { let content: String; let post_id: Int; let parent_id: Int? }
    struct FollowBody: Encodable { let community_id: Int; let follow: Bool }
    struct BlockPersonBody: Encodable { let person_id: Int; let block: Bool }
    struct BlockCommunityBody: Encodable { let community_id: Int; let block: Bool }
    struct BlockInstanceBody: Encodable { let instance_id: Int; let block: Bool }
    struct PostReportBody: Encodable { let post_id: Int; let reason: String }
    struct CommentReportBody: Encodable { let comment_id: Int; let reason: String }
    struct CreatePostBody: Encodable {
        let name: String
        let community_id: Int
        let url: String?
        let body: String?
        let nsfw: Bool
        let alt_text: String?
        let tags: [Int]?
    }
    struct EditPostBody: Encodable {
        let post_id: Int
        let name: String
        let url: String?
        let body: String?
        let nsfw: Bool
        let alt_text: String?
        let tags: [Int]?
    }
    struct DeletePostBody: Encodable { let post_id: Int; let deleted: Bool }
    struct EditCommentBody: Encodable { let comment_id: Int; let content: String }
    struct DeleteCommentBody: Encodable { let comment_id: Int; let deleted: Bool }

    struct CommunityView: Decodable {
        let community: Community
    }
    struct CommunityResponse: Decodable {
        let community_view: CommunityView
    }
    /// `GET community/list`.
    struct CommunityListResponse: Decodable {
        struct View: Decodable {
            let community: Community
            let community_actions: CommunityActions?

            var item: CommunityListItem {
                .init(
                    community: community.model,
                    subscription: SubscriptionState(v4: community_actions) ?? .notSubscribed,
                    activeMonth: community.users_active_month, posts: community.posts
                )
            }
        }
        let items: [View]
        let next_page: String?
    }
    /// `GET community`.
    struct CommunityDetailsResponse: Decodable {
        struct View: Decodable {
            let community: Community
            let community_actions: CommunityActions?
            let tags: [Tag]?
        }
        struct ModeratorView: Decodable { let moderator: Person }
        let community_view: View
        let moderators: [ModeratorView]?

        var details: CommunityDetails {
            let community = community_view.community
            let actions = community_view.community_actions
            return .init(
                community: community.model,
                // v4 splits the old description into a one-line summary and the long sidebar.
                sidebar: community.sidebar.nilIfBlank ?? community.summary.nilIfBlank,
                stats: .init(
                    subscribers: community.subscribers ?? 0, localSubscribers: community.subscribers_local,
                    posts: community.posts ?? 0, comments: community.comments ?? 0,
                    activeDay: community.users_active_day ?? 0, activeWeek: community.users_active_week ?? 0,
                    activeMonth: community.users_active_month ?? 0, activeHalfYear: community.users_active_half_year ?? 0
                ),
                created: community.published_at,
                moderators: (moderators ?? []).map(\.moderator.model),
                subscription: SubscriptionState(v4: actions) ?? .notSubscribed,
                isBlocked: actions?.blocked_at != nil,
                isBanned: actions?.received_ban_at != nil,
                postingRestrictedToMods: community.posting_restricted_to_mods ?? false,
                tags: (community_view.tags ?? []).filter { $0.deleted != true }.map(\.model),
                notifications: actions?.notifications.flatMap(CommunityNotifications.init) ?? .repliesAndMentions,
                isDeleted: community.deleted ?? false, isRemoved: community.removed ?? false,
                draft: CommunityDraft(
                    name: community.name, title: community.title ?? "", summary: community.summary ?? "",
                    sidebar: community.sidebar ?? "", isNSFW: community.nsfw ?? false,
                    postingRestrictedToMods: community.posting_restricted_to_mods ?? false,
                    visibility: community.visibility.flatMap(CommunityVisibility.init) ?? .public)
            )
        }
    }

    struct SearchResponse: Decodable {
        let communities: [CommunityView]?
        let posts: [PostView]?
        let comments: [CommentView]?
        let persons: [PersonDetailsResponse.PersonView]?
        /// The object an address or link in the search term points to.
        let resolve: ResolvedView?
        let next_page: String?
    }
    struct UploadImageResponse: Decodable {
        let image_url: String
        let filename: String
    }
    struct DeleteMediaBody: Encodable { let filename: String }

    struct DeleteAccountBody: Encodable { let password: String; let delete_content: Bool }
    struct EmptyBody: Encodable {}
}

extension Vote {
    init(isUpvote: Bool?) {
        switch isUpvote {
        case true?: self = .up
        case false?: self = .down
        case nil: self = .none
        }
    }

    var isUpvote: Bool? {
        switch self {
        case .up: true
        case .down: false
        case .none: nil
        }
    }
}

extension SubscriptionState {
    init?(v4 actions: V4.CommunityActions?) {
        guard let actions else {
            self = .notSubscribed
            return
        }
        switch actions.follow_state {
        case "accepted": self = .subscribed
        case "pending", "approval_required": self = .pending
        case nil: self = actions.followed_at == nil ? .notSubscribed : .subscribed
        default: self = .notSubscribed
        }
    }
}
