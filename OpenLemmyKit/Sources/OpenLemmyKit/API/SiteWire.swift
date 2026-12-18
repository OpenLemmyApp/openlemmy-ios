import Foundation

// Wire types shared by both API versions for site settings, taglines and custom emojis.

enum SiteWire {
    /// Both versions send an emoji the same way.
    struct CustomEmojiResponse: Decodable { let custom_emoji: V4.CustomEmojiView }
    struct Tagline: Decodable {
        let id: Int
        let content: String
        var model: OpenLemmyKit.Tagline { .init(id: id, content: content) }
    }
    struct CreateEmojiBody: Encodable {
        let category: String
        let shortcode: String
        let image_url: String
        let alt_text: String
        let keywords: [String]

        init(_ draft: CustomEmojiDraft) {
            category = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
            shortcode = CustomEmojiDraft.cleanShortcode(draft.shortcode)
            image_url = draft.imageURL.absoluteString
            alt_text = draft.altText.trimmingCharacters(in: .whitespacesAndNewlines)
            keywords = draft.cleanKeywords
        }
    }
    /// Lemmy 0.19 can't change the shortcode, so it is left out there.
    struct EditEmojiBody: Encodable {
        let id: Int
        let shortcode: String?
        let category: String
        let image_url: String
        let alt_text: String
        let keywords: [String]

        init(id: Int, _ draft: CustomEmojiDraft, withShortcode: Bool) {
            let create = CreateEmojiBody(draft)
            self.id = id
            shortcode = withShortcode ? create.shortcode : nil
            category = create.category
            image_url = create.image_url
            alt_text = create.alt_text
            keywords = create.keywords
        }
    }
    struct IDBody: Encodable { let id: Int }
}
