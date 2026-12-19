import Foundation

// Wire types for Lemmy API v3 (Lemmy 0.19.x). Property names match the JSON exactly.
// Nearly everything is optional so small server differences don't break decoding.

enum V3 {
    struct Person: Decodable {
        let id: Int
        let name: String
        let display_name: String?
        let avatar: String?
        let actor_id: String?
        let local: Bool?
        let bot_account: Bool?
        let bio: String?
        let banner: String?
        let published: Date?
        let matrix_user_id: String?
        let banned: Bool?
        let instance_id: Int?

        var model: OpenLemmyKit.Person {
            .init(
                id: id, name: name, displayName: display_name.nilIfBlank,
                avatarURL: avatar.nonEmptyURL, actorID: actor_id.nonEmptyURL,
                isLocal: local ?? false, isBot: bot_account ?? false,
                instanceID: instance_id
            )
        }
    }

    struct Community: Decodable {
        let id: Int
        let name: String
        let title: String?
        let description: String?
        let icon: String?
        let banner: String?
        let actor_id: String?
        let nsfw: Bool?
        let local: Bool?
        let published: Date?
        let posting_restricted_to_mods: Bool?
        let deleted: Bool?
        let removed: Bool?
        let instance_id: Int?

        func model(subscribers: Int? = nil) -> OpenLemmyKit.Community {
            var community = OpenLemmyKit.Community(
                id: id, name: name, title: title.nilIfBlank ?? name, summary: description.nilIfBlank,
                iconURL: icon.nonEmptyURL, bannerURL: banner.nonEmptyURL,
                actorID: actor_id.nonEmptyURL, isNSFW: nsfw ?? false, isLocal: local ?? false,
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
        let published: Date
        let updated: Date?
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
    }

    struct PostCounts: Decodable {
        let comments: Int?
        let score: Int?
        let upvotes: Int?
        let downvotes: Int?
    }

    struct ImageDetails: Decodable {
        let width: Int?
        let height: Int?
    }

    struct PostView: Decodable {
        let post: Post
        let creator: Person
        let community: Community
        let counts: PostCounts?
        let image_details: ImageDetails?
        let subscribed: String?
        let saved: Bool?
        let read: Bool?
        let hidden: Bool?
        let my_vote: Int?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?
        let unread_comments: Int?

        var model: OpenLemmyKit.Post {
            var creator = creator.model
            creator.isAdmin = creator_is_admin ?? false
            creator.isModerator = creator_is_moderator ?? false
            creator.isBannedFromCommunity = creator_banned_from_community ?? false
            let size = image_details.flatMap { details -> ImageSize? in
                guard let w = details.width, let h = details.height, w > 0, h > 0 else { return nil }
                return ImageSize(width: w, height: h)
            }
            return .init(
                id: post.id, title: post.name, body: post.body.nilIfBlank, url: post.url.nonEmptyURL,
                thumbnailURL: post.thumbnail_url.nonEmptyURL, imageSize: size,
                urlContentType: post.url_content_type, altText: post.alt_text.nilIfBlank,
                embedTitle: post.embed_title.nilIfBlank, embedDescription: post.embed_description.nilIfBlank,
                embedVideoURL: post.embed_video_url.nonEmptyURL, apID: post.ap_id.nonEmptyURL,
                published: post.published, updated: post.updated, isNSFW: post.nsfw ?? false,
                isLocked: post.locked ?? false, isRemoved: post.removed ?? false,
                isDeleted: post.deleted ?? false, isFeaturedInCommunity: post.featured_community ?? false,
                isFeaturedOnInstance: post.featured_local ?? false, creator: creator,
                community: community.model(), score: counts?.score ?? 0,
                upvotes: counts?.upvotes ?? 0, downvotes: counts?.downvotes ?? 0,
                commentCount: counts?.comments ?? 0, unreadComments: unread_comments,
                myVote: Vote(rawValue: my_vote ?? 0) ?? .none, isSaved: saved ?? false,
                isRead: read ?? false, isHidden: hidden ?? false,
                subscription: SubscriptionState(v3: subscribed)
            )
        }
    }

    struct GetPostsResponse: Decodable {
        let posts: [PostView]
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
        let published: Date
        let updated: Date?
        let deleted: Bool?
        let removed: Bool?
        let distinguished: Bool?
        let ap_id: String?
    }

    struct CommentCounts: Decodable {
        let score: Int?
        let upvotes: Int?
        let downvotes: Int?
        let child_count: Int?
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
        let counts: CommentCounts?
        let saved: Bool?
        let my_vote: Int?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?

        var model: OpenLemmyKit.Comment {
            var creator = creator.model
            creator.isAdmin = creator_is_admin ?? false
            creator.isModerator = creator_is_moderator ?? false
            creator.isBannedFromCommunity = creator_banned_from_community ?? false
            return .init(
                id: comment.id, postID: comment.post_id, content: comment.content,
                path: OpenLemmyKit.Comment.parsePath(comment.path), published: comment.published,
                updated: comment.updated, isDeleted: comment.deleted ?? false,
                isRemoved: comment.removed ?? false, isDistinguished: comment.distinguished ?? false,
                apID: comment.ap_id.nonEmptyURL, creator: creator, score: counts?.score ?? 0,
                upvotes: counts?.upvotes ?? 0, downvotes: counts?.downvotes ?? 0,
                childCount: counts?.child_count ?? 0, myVote: Vote(rawValue: my_vote ?? 0) ?? .none,
                isSaved: saved ?? false
            ).withContext(post: post?.name, community: community?.model())
        }
    }

    struct PersonDetailsResponse: Decodable {
        struct PersonView: Decodable {
            struct Counts: Decodable {
                let post_count: Int?
                let comment_count: Int?
            }
            let person: Person
            let counts: Counts?
            let is_admin: Bool?
        }
        struct ModeratorView: Decodable { let community: Community }

        let person_view: PersonView
        let posts: [PostView]?
        let comments: [CommentView]?
        let moderates: [ModeratorView]?

        var profile: PersonProfile {
            let raw = person_view.person
            var person = raw.model
            person.isAdmin = person_view.is_admin ?? false
            return PersonProfile(
                person: person, bio: raw.bio.nilIfBlank, bannerURL: raw.banner.nonEmptyURL,
                joined: raw.published, postCount: person_view.counts?.post_count ?? 0,
                commentCount: person_view.counts?.comment_count ?? 0, isBanned: raw.banned ?? false,
                matrixID: raw.matrix_user_id.nilIfBlank,
                moderates: (moderates ?? []).map { $0.community.model() }
            )
        }
    }

    /// Only the fields set are sent; Lemmy leaves the rest unchanged.
    struct SaveUserSettingsBody: Encodable {
        var display_name: String?
        var bio: String?
        var avatar: String?
        var banner: String?
    }

    struct GetCommentsResponse: Decodable {
        let comments: [CommentView]
    }

    struct CommentResponse: Decodable {
        let comment_view: CommentView
    }

    struct GetSiteResponse: Decodable {
        struct SiteView: Decodable {
            struct Site: Decodable {
                let name: String
                let description: String?
                let sidebar: String?
                let icon: String?
                let banner: String?
            }
            struct LocalSite: Decodable {
                let registration_mode: String?
                let enable_nsfw: Bool?
                let captcha_enabled: Bool?
                let require_email_verification: Bool?
                let application_question: String?
                let actor_name_max_length: Int?
            }
            struct Counts: Decodable {
                let users_active_month: Int?
            }
            let site: Site
            let local_site: LocalSite?
            let counts: Counts?
        }

        struct MyUserInfo: Decodable {
            struct LocalUserView: Decodable {
                struct LocalUser: Decodable {
                    let show_nsfw: Bool?
                    let blur_nsfw: Bool?
                    let admin: Bool?
                    let show_avatars: Bool?
                    let collapse_bot_comments: Bool?
                    let enable_animated_images: Bool?
                }
                let person: Person
                let local_user: LocalUser?
                let local_user_vote_display_mode: VoteDisplayMode?
            }
            struct CommunityRef: Decodable { let community: Community? }
            struct PersonBlock: Decodable { let target: Person? }
            struct InstanceBlock: Decodable {
                struct Instance: Decodable { let id: Int; let domain: String }
                let instance: Instance?
            }

            let local_user_view: LocalUserView
            let follows: [CommunityRef]?
            let moderates: [CommunityRef]?
            let community_blocks: [CommunityRef]?
            let person_blocks: [PersonBlock]?
            let instance_blocks: [InstanceBlock]?

            var model: MyUser {
                let admin = local_user_view.local_user?.admin ?? false
                var person = local_user_view.person.model
                person.isAdmin = admin
                return MyUser(
                    person: person, isAdmin: admin,
                    showNSFW: local_user_view.local_user?.show_nsfw ?? false,
                    blurNSFW: local_user_view.local_user?.blur_nsfw ?? true,
                    follows: (follows ?? []).compactMap { $0.community?.model() },
                    moderates: (moderates ?? []).compactMap { $0.community?.model() },
                    blockedCommunities: (community_blocks ?? []).compactMap { $0.community?.model() },
                    blockedPeople: (person_blocks ?? []).compactMap { $0.target?.model },
                    blockedInstances: (instance_blocks ?? []).compactMap {
                        $0.instance.map { BlockedInstance(id: $0.id, host: $0.domain, on: .v3) }
                    },
                    display: DisplayPreferences(
                        showScores: local_user_view.local_user_vote_display_mode?.showsNumbers,
                        showAvatars: local_user_view.local_user?.show_avatars ?? true,
                        collapseBotComments: local_user_view.local_user?.collapse_bot_comments ?? false,
                        animatedImages: local_user_view.local_user?.enable_animated_images)
                )
            }
        }

        let site_view: SiteView
        let version: String
        let my_user: MyUserInfo?

        func model(host: String) -> InstanceInfo {
            let site = site_view.site
            let local = site_view.local_site
            return InstanceInfo(
                host: host, name: site.name, summary: site.description.nilIfBlank,
                sidebar: site.sidebar.nilIfBlank, iconURL: site.icon.nonEmptyURL,
                bannerURL: site.banner.nonEmptyURL, version: version, apiVersion: .v3,
                registrationMode: RegistrationMode(raw: local?.registration_mode),
                allowsNSFW: local?.enable_nsfw ?? false, captchaEnabled: local?.captcha_enabled ?? false,
                emailVerificationRequired: local?.require_email_verification ?? false,
                applicationQuestion: local?.application_question.nilIfBlank,
                activeUsersMonth: site_view.counts?.users_active_month,
                usernameLength: 3...max(3, local?.actor_name_max_length ?? 20)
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
    }

    struct PostLikeBody: Encodable { let post_id: Int; let score: Int }
    struct CommentLikeBody: Encodable { let comment_id: Int; let score: Int }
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
    }
    struct EditPostBody: Encodable {
        let post_id: Int
        let name: String
        let url: String?
        let body: String?
        let nsfw: Bool
        let alt_text: String?
    }
    struct DeletePostBody: Encodable { let post_id: Int; let deleted: Bool }
    struct EditCommentBody: Encodable { let comment_id: Int; let content: String }
    struct DeleteCommentBody: Encodable { let comment_id: Int; let deleted: Bool }

    struct CommunityView: Decodable {
        struct Counts: Decodable { let subscribers: Int? }
        let community: Community
        let counts: Counts?
    }
    struct CommunityResponse: Decodable {
        let community_view: CommunityView
    }
    /// `GET community`.
    struct CommunityDetailsResponse: Decodable {
        struct View: Decodable {
            struct Counts: Decodable {
                let subscribers: Int?
                let subscribers_local: Int?
                let posts: Int?
                let comments: Int?
                let users_active_day: Int?
                let users_active_week: Int?
                let users_active_month: Int?
                let users_active_half_year: Int?
            }
            let community: Community
            let subscribed: String?
            let blocked: Bool?
            let banned_from_community: Bool?
            let counts: Counts?
        }
        struct ModeratorView: Decodable { let moderator: Person }
        let community_view: View
        let moderators: [ModeratorView]?

        var details: CommunityDetails {
            let view = community_view
            let counts = view.counts
            return .init(
                community: view.community.model(subscribers: counts?.subscribers),
                sidebar: view.community.description.nilIfBlank,
                stats: .init(
                    subscribers: counts?.subscribers ?? 0, localSubscribers: counts?.subscribers_local,
                    posts: counts?.posts ?? 0, comments: counts?.comments ?? 0,
                    activeDay: counts?.users_active_day ?? 0, activeWeek: counts?.users_active_week ?? 0,
                    activeMonth: counts?.users_active_month ?? 0, activeHalfYear: counts?.users_active_half_year ?? 0
                ),
                created: view.community.published,
                moderators: (moderators ?? []).map(\.moderator.model),
                subscription: SubscriptionState(v3: view.subscribed) ?? .notSubscribed,
                isBlocked: view.blocked ?? false,
                isBanned: view.banned_from_community ?? false,
                postingRestrictedToMods: view.community.posting_restricted_to_mods ?? false,
                isDeleted: view.community.deleted ?? false, isRemoved: view.community.removed ?? false,
                draft: CommunityDraft(
                    name: view.community.name, title: view.community.title ?? "",
                    sidebar: view.community.description ?? "", isNSFW: view.community.nsfw ?? false,
                    postingRestrictedToMods: view.community.posting_restricted_to_mods ?? false)
            )
        }
    }

    /// `GET community/list`.
    struct CommunityListResponse: Decodable {
        struct View: Decodable {
            struct Counts: Decodable {
                let subscribers: Int?
                let posts: Int?
                let users_active_month: Int?
            }
            let community: Community
            let subscribed: String?
            let counts: Counts?

            var item: CommunityListItem {
                .init(
                    community: community.model(subscribers: counts?.subscribers),
                    subscription: SubscriptionState(v3: subscribed) ?? .notSubscribed,
                    activeMonth: counts?.users_active_month, posts: counts?.posts
                )
            }
        }
        let communities: [View]
    }
    struct SearchResponse: Decodable {
        let communities: [CommunityView]?
        let posts: [PostView]?
        let users: [PersonDetailsResponse.PersonView]?
    }
    struct ResolvePersonResponse: Decodable {
        let person: PersonDetailsResponse.PersonView?
    }
    /// pict-rs answers uploads with `{"msg": "ok", "files": [{"file": "...", "delete_token": "..."}]}`.
    struct PictrsResponse: Decodable {
        struct File: Decodable { let file: String; let delete_token: String? }
        let msg: String?
        let files: [File]?
    }

    struct DeleteAccountBody: Encodable { let password: String; let delete_content: Bool }
    struct EmptyBody: Encodable {}
}

extension SubscriptionState {
    init?(v3 raw: String?) {
        switch raw {
        case "Subscribed": self = .subscribed
        case "Pending", "ApprovalRequired": self = .pending
        case "NotSubscribed": self = .notSubscribed
        default: return nil
        }
    }
}
