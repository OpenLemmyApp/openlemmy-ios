import Foundation

extension V3 {
    struct ListMediaResponse: Decodable {
        struct View: Decodable { let local_image: LocalImage }
        struct LocalImage: Decodable {
            let pictrs_alias: String
            let pictrs_delete_token: String
            let published: Date
        }
        let images: [View]
    }
}

extension LemmyV3Client {
    public func uploads(cursor: String?) async throws -> Page<Upload> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let page = cursor.flatMap(Int.init) ?? 1
        let limit = 50
        let response: V3.ListMediaResponse
        do {
            response = try await http.get("account/list_media", query: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "limit", value: String(limit)),
            ])
        } catch LemmyError.http(status: 404) {
            // Added in Lemmy 0.19.4.
            throw LemmyError.unsupported
        }
        let uploads = response.images.compactMap { view -> Upload? in
            let file = view.local_image
            guard UploadedImage.isSafePathPart(file.pictrs_alias),
                  let url = OnionAddress.baseURL(host: host).flatMap({ URL(string: "\($0.absoluteString)/pictrs/image/\(file.pictrs_alias)") }) else { return nil }
            let token = UploadedImage.isSafePathPart(file.pictrs_delete_token) ? file.pictrs_delete_token : nil
            return Upload(
                image: UploadedImage(url: url, filename: file.pictrs_alias, deleteToken: token),
                date: file.published,
                thumbnailURL: url.appending(queryItems: [
                    URLQueryItem(name: "format", value: "webp"), URLQueryItem(name: "thumbnail", value: "256"),
                ]))
        }
        return Page(items: uploads, nextCursor: response.images.count < limit ? nil : String(page + 1))
    }
}
