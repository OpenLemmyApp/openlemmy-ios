import Foundation

/// A whole instance you blocked. What that hides depends on the Lemmy version:
/// - 0.19: its communities, joined ones too, and private messages from its people.
///   What its people write in other communities still shows.
/// - 1.0: its communities, except the ones you joined, and its people everywhere.
public struct BlockedInstance: Identifiable, Hashable, Sendable {
    public var id: Int
    public var host: String
    /// Lemmy 1.0 keeps the two apart, so the website can block only one of them.
    public var hidesCommunities: Bool
    public var hidesPeople: Bool
    public var keepsJoinedCommunities: Bool

    public init(id: Int, host: String, hidesCommunities: Bool, hidesPeople: Bool, keepsJoinedCommunities: Bool) {
        self.id = id
        self.host = host
        self.hidesCommunities = hidesCommunities
        self.hidesPeople = hidesPeople
        self.keepsJoinedCommunities = keepsJoinedCommunities
    }

    /// What blocking this whole instance gives on the given API.
    public init(id: Int, host: String, on version: APIVersion) {
        self.init(
            id: id, host: host, hidesCommunities: true,
            hidesPeople: version == .v4, keepsJoinedCommunities: version == .v4)
    }
}

extension MyUser {
    /// The instance block that hides this community from feeds, if any.
    public func instanceBlock(hiding community: Community) -> BlockedInstance? {
        guard let id = community.instanceID,
              let block = blockedInstances.first(where: { $0.id == id && $0.hidesCommunities }) else { return nil }
        if block.keepsJoinedCommunities, follows.contains(where: { $0.id == community.id }) { return nil }
        return block
    }

    /// The instance block that hides what this person writes, if any.
    public func instanceBlock(hiding person: Person) -> BlockedInstance? {
        guard let id = person.instanceID else { return nil }
        return blockedInstances.first { $0.id == id && $0.hidesPeople }
    }

    /// Blocked by name, or through their instance.
    public func hides(_ person: Person) -> Bool {
        blockedPersonIDs.contains(person.id) || instanceBlock(hiding: person) != nil
    }

    /// Posts that stay out of feeds because of any block.
    public func hides(_ post: Post) -> Bool {
        hides(post.creator) || blockedCommunityIDs.contains(post.community.id)
            || instanceBlock(hiding: post.community) != nil
    }
}
