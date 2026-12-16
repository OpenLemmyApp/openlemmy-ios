import Foundation

extension V3 {
    struct RawSiteResponse: Decodable { let my_user: JSONValue? }
}

extension LemmyV3Client {
    public func exportSettings() async throws -> SettingsBackup {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        return try await LemmyError.explainingBackupLimit {
            SettingsBackup(try await http.get("user/export_settings", as: [String: JSONValue].self))
        }
    }

    public func importSettings(_ backup: SettingsBackup, parts: Set<SettingsBackup.Part>) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let site: V3.RawSiteResponse = try await http.get("site")
        guard let account = site.my_user else { throw LemmyError.notLoggedIn }
        let body = try backup.request(restoring: parts, account: account, on: .v3)
        try await LemmyError.explainingBackupLimit {
            let _: IgnoredResponse = try await http.send(.post, "user/import_settings", body: body)
        }
    }
}
