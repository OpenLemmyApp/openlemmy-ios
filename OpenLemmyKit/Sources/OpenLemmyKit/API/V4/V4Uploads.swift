import Foundation

extension V4 {
    struct MediaListResponse: Decodable {
        struct View: Decodable {
            let local_image: LocalImage
            let post: PostTitle?
        }
        struct LocalImage: Decodable {
            let pictrs_alias: String
            let published_at: Date
            let thumbnail_for_post_id: Int?
        }
        struct PostTitle: Decodable { let name: String }
        let items: [View]
        let next_page: String?
    }
}

extension LemmyV4Client {
    public func uploads(cursor: String?) async throws -> Page<Upload> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        var query = [URLQueryItem(name: "limit", value: "50")]
        if let cursor { query.append(URLQueryItem(name: "page_cursor", value: cursor)) }
        let response: V4.MediaListResponse = try await http.get("account/media/list", query: query)
        let uploads = response.items.compactMap { view -> Upload? in
            let file = view.local_image
            guard UploadedImage.isSafePathPart(file.pictrs_alias) else { return nil }
            let url = http.apiBase.appending(path: "image").appending(path: file.pictrs_alias)
            return Upload(
                image: UploadedImage(url: url, filename: file.pictrs_alias),
                date: file.published_at,
                thumbnailURL: url.appending(queryItems: [
                    URLQueryItem(name: "file_type", value: "webp"), URLQueryItem(name: "max_size", value: "256"),
                ]),
                previewOfPost: file.thumbnail_for_post_id == nil ? nil : view.post?.name ?? "")
        }
        return Page(items: uploads, nextCursor: response.next_page)
    }
}
