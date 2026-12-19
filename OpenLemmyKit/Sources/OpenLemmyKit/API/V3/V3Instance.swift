import Foundation

extension V3 {
    struct AdminsResponse: Decodable {
        struct View: Decodable { let person: Person }
        let admins: [View]
    }
    struct AddAdminBody: Encodable { let person_id: Int; let added: Bool }
    struct AllMediaResponse: Decodable {
        struct View: Decodable {
            struct LocalImage: Decodable {
                let pictrs_alias: String
                let pictrs_delete_token: String
                let published: Date
            }
            let local_image: LocalImage
            let person: Person
        }
        let images: [View]
    }
    struct InstanceListsBody: Encodable {
        let allowed_instances: [String]?
        let blocked_instances: [String]?
    }
}

extension LemmyV3Client {
    // Lemmy 0.19 keeps both lists in the site settings, replaced as a whole.

    public func setInstanceBlocked(_ domain: String, _ blocked: Bool, reason: String, expires: Date?) async throws {
        try await changeInstanceList(domain, add: blocked, allowList: false)
    }

    public func setInstanceAllowed(_ domain: String, _ allowed: Bool, reason: String) async throws {
        try await changeInstanceList(domain, add: allowed, allowList: true)
    }

    private func changeInstanceList(_ domain: String, add: Bool, allowList: Bool) async throws {
        try requireSignIn()
        guard let domain = InstanceDomain.clean(domain) else { throw LemmyError.invalidInstance(domain) }
        await FederatedInstancesCache.shared.forget(host)
        let response: V3.FederatedInstancesResponse = try await http.get("federated_instances")
        guard let lists = response.federated_instances else { throw LemmyError.decoding("No instance list") }
        var current = ((allowList ? lists.allowed : lists.blocked) ?? []).map { $0.domain.lowercased() }
        if add {
            guard !current.contains(domain) else { return }
            current.append(domain)
        } else {
            guard current.contains(domain) else { return }
            current.removeAll { $0 == domain }
        }
        let body = allowList
            ? V3.InstanceListsBody(allowed_instances: current, blocked_instances: nil)
            : V3.InstanceListsBody(allowed_instances: nil, blocked_instances: current)
        let _: IgnoredResponse = try await http.send(.put, "site", body: body)
        await FederatedInstancesCache.shared.forget(host)
    }

    public func admins() async throws -> [Person] {
        let response: V3.AdminsResponse = try await http.get("site")
        return response.admins.map { view in
            var person = view.person.model
            person.isAdmin = true
            return person
        }
    }

    public func setAdmin(personID: Int, _ added: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "admin/add", body: V3.AddAdminBody(person_id: personID, added: added))
    }

    public func allMedia(cursor: String?) async throws -> Page<InstanceMedia> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        let limit = 50
        var items: [URLQueryItem] = []
        items.add("page", page)
        items.add("limit", limit)
        let response: V3.AllMediaResponse = try await http.get("admin/list_all_media", query: items)
        let media = response.images.compactMap { view -> InstanceMedia? in
            let file = view.local_image
            guard UploadedImage.isSafePathPart(file.pictrs_alias),
                  let url = OnionAddress.baseURL(host: host).flatMap({ URL(string: "\($0.absoluteString)/pictrs/image/\(file.pictrs_alias)") }) else { return nil }
            let token = UploadedImage.isSafePathPart(file.pictrs_delete_token) ? file.pictrs_delete_token : nil
            let upload = Upload(
                image: UploadedImage(url: url, filename: file.pictrs_alias, deleteToken: token), date: file.published,
                thumbnailURL: url.appending(queryItems: [
                    URLQueryItem(name: "format", value: "webp"), URLQueryItem(name: "thumbnail", value: "256"),
                ]))
            return InstanceMedia(upload: upload, uploader: view.person.model)
        }
        return Page(items: media, nextCursor: response.images.count < limit ? nil : String(page + 1))
    }

    /// 0.19 deletes with the token pict-rs gave the uploader, which admins also see.
    public func deleteMedia(_ media: InstanceMedia) async throws {
        try await deleteImage(media.upload.image)
    }
}
