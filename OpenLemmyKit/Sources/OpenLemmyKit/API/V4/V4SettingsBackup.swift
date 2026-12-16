import Foundation

extension LemmyV4Client {
    public func exportSettings() async throws -> SettingsBackup {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        return try await LemmyError.explainingBackupLimit {
            SettingsBackup(try await http.get("account/settings/export", as: [String: JSONValue].self))
        }
    }

    public func importSettings(_ backup: SettingsBackup, parts: Set<SettingsBackup.Part>) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let account: JSONValue = try await http.get("account")
        let body = try backup.request(restoring: parts, account: account, on: .v4)
        try await LemmyError.explainingBackupLimit {
            let _: IgnoredResponse = try await http.send(.post, "account/settings/import", body: body)
        }
    }
}
