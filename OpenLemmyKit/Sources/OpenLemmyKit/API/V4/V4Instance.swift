import Foundation

extension V4 {
    struct AdminsResponse: Decodable {
        struct View: Decodable { let person: Person }
        let admins: [View]
    }
    struct AddAdminBody: Encodable { let person_id: Int; let added: Bool }
    struct AdminBlockInstanceBody: Encodable {
        let instance: String
        let block: Bool
        let reason: String
        let expires_at: Int?
    }
    struct AllowInstanceBody: Encodable { let instance: String; let allow: Bool; let reason: String }
    struct AllMediaView: Decodable {
        struct LocalImage: Decodable {
            let pictrs_alias: String
            let published_at: Date
            let thumbnail_for_post_id: Int?
        }
        struct PostTitle: Decodable { let name: String }
        let local_image: LocalImage
        let person: Person
        let post: PostTitle?
    }
    struct DeleteImageBody: Encodable { let filename: String }
}

extension LemmyV4Client {
    public func setInstanceBlocked(_ domain: String, _ blocked: Bool, reason: String, expires: Date?) async throws {
        try requireSignIn()
        guard let domain = InstanceDomain.clean(domain) else { throw LemmyError.invalidInstance(domain) }
        let body = V4.AdminBlockInstanceBody(
            instance: domain, block: blocked, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            expires_at: blocked ? expires.map { Int($0.timeIntervalSince1970) } : nil)
        let _: IgnoredResponse = try await http.send(.post, "admin/instance/block", body: body)
    }

    public func setInstanceAllowed(_ domain: String, _ allowed: Bool, reason: String) async throws {
        try requireSignIn()
        guard let domain = InstanceDomain.clean(domain) else { throw LemmyError.invalidInstance(domain) }
        let body = V4.AllowInstanceBody(instance: domain, allow: allowed, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
        let _: IgnoredResponse = try await http.send(.post, "admin/instance/allow", body: body)
    }

    public func admins() async throws -> [Person] {
        let response: V4.AdminsResponse = try await http.get("site")
        return response.admins.map { view in
            var person = view.person.model
            person.isAdmin = true
            return person
        }
    }

    public func setAdmin(personID: Int, _ added: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "admin/add", body: V4.AddAdminBody(person_id: personID, added: added))
    }

    public func allMedia(cursor: String?) async throws -> Page<InstanceMedia> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("page_cursor", cursor)
        items.add("limit", 50)
        let response: V4.Paged<V4.AllMediaView> = try await http.get("image/list", query: items)
        let media = response.items.compactMap { view -> InstanceMedia? in
            let file = view.local_image
            guard UploadedImage.isSafePathPart(file.pictrs_alias) else { return nil }
            let url = http.apiBase.appending(path: "image").appending(path: file.pictrs_alias)
            let upload = Upload(
                image: UploadedImage(url: url, filename: file.pictrs_alias), date: file.published_at,
                thumbnailURL: url.appending(queryItems: [
                    URLQueryItem(name: "file_type", value: "webp"), URLQueryItem(name: "max_size", value: "256"),
                ]),
                previewOfPost: file.thumbnail_for_post_id == nil ? nil : view.post?.name ?? "")
            return InstanceMedia(upload: upload, uploader: view.person.model)
        }
        return Page(items: media, nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    /// Removes the file from pict-rs for good, whoever uploaded it.
    public func deleteMedia(_ media: InstanceMedia) async throws {
        try requireSignIn()
        guard UploadedImage.isSafePathPart(media.upload.image.filename) else { throw LemmyError.unsupported }
        let _: IgnoredResponse = try await http.send(.delete, "image", body: V4.DeleteImageBody(filename: media.upload.image.filename))
    }
}
