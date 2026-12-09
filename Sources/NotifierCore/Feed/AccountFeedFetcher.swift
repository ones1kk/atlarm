import Foundation

public enum AccountFeedFetcherError: Error, Equatable, Sendable {
    /// The account has no site with a resolved cloudId, so there is nothing to route to.
    case noResolvedSite
}

/// Fetches all notifications of one account, one routed scope per site (plan 2.4).
public struct AccountFeedFetcher: Sendable {
    public struct Result: Sendable, Equatable {
        public var nodes: [NotificationHeadItemDTO]
        /// cloudId of the site each notification was fetched from, by notification id.
        public var cloudIDByNotificationID: [String: String]
        public var unseenNotificationCount: Int
        public var hasMore: Bool

        public init(
            nodes: [NotificationHeadItemDTO], cloudIDByNotificationID: [String: String],
            unseenNotificationCount: Int, hasMore: Bool
        ) {
            self.nodes = nodes
            self.cloudIDByNotificationID = cloudIDByNotificationID
            self.unseenNotificationCount = unseenNotificationCount
            self.hasMore = hasMore
        }
    }

    public let client: any AtlassianClientProtocol

    public init(client: any AtlassianClientProtocol) {
        self.client = client
    }

    /// Every call carries `collabContextRoutingAri`: some tenants return nothing (or only old
    /// notifications) without it. Each site is fetched in parallel and merged: de-duplicated by
    /// notification id (later sites win), sorted by timestamp descending when there are several
    /// sites, unseen counts summed, `hasMore` OR-ed.
    public func fetch(
        account: Account, credentials: Credentials, flat: Bool, readState: ReadState?
    ) async throws -> Result {
        let cloudIDs = account.cloudIDs
        guard !cloudIDs.isEmpty else { throw AccountFeedFetcherError.noResolvedSite }
        let client = self.client

        let results = try await withThrowingTaskGroup(of: (Int, String, FeedPaginator.Result).self) { group in
            for (index, cloudID) in cloudIDs.enumerated() {
                group.addTask {
                    let result = try await FeedPaginator.fetchAll { after in
                        try await client.myNotifications(credentials, after: after, flat: flat, readState: readState, cloudID: cloudID)
                    }
                    return (index, cloudID, result)
                }
            }
            var collected: [(Int, String, FeedPaginator.Result)] = []
            for try await item in group { collected.append(item) }
            return collected.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
        }

        return Self.merge(results)
    }

    static func merge(_ results: [(cloudID: String, result: FeedPaginator.Result)]) -> Result {
        var order: [String] = []
        var byID: [String: NotificationHeadItemDTO] = [:]
        var cloudIDByID: [String: String] = [:]
        for (cloudID, result) in results {
            for node in result.nodes {
                let id = node.headNotification.notificationId
                if byID[id] == nil { order.append(id) }
                byID[id] = node
                cloudIDByID[id] = cloudID
            }
        }
        struct Entry {
            let index: Int
            let node: NotificationHeadItemDTO
            let date: Date
        }
        var entries: [Entry] = []
        for (index, id) in order.enumerated() {
            let node = byID[id]!
            let date = TimestampParser.parse(node.headNotification.timestamp) ?? .distantPast
            entries.append(Entry(index: index, node: node, date: date))
        }
        // One site keeps the server order. Several sites: newest first, ties keep first-seen order.
        if results.count > 1 {
            entries.sort { $0.date != $1.date ? $0.date > $1.date : $0.index < $1.index }
        }

        return Result(
            nodes: entries.map(\.node),
            cloudIDByNotificationID: cloudIDByID,
            unseenNotificationCount: results.reduce(0) { $0 + $1.result.unseenNotificationCount },
            hasMore: results.contains { $0.result.hasMore })
    }
}
