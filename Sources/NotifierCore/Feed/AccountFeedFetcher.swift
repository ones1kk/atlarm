import Foundation

/// Fetches all notifications of one account, across hostname-hint scopes (plan 2.4).
public struct AccountFeedFetcher: Sendable {
    public let client: any AtlassianClientProtocol

    public init(client: any AtlassianClientProtocol) {
        self.client = client
    }

    /// Without resolved hints this is a single unscoped fetch. With hints, every cloudId is
    /// fetched in parallel and merged: de-duplicated by notification id (later scopes win),
    /// sorted by timestamp descending, unseen counts summed, `hasMore` OR-ed.
    public func fetch(
        account: Account, credentials: Credentials, flat: Bool, readState: ReadState?
    ) async throws -> FeedPaginator.Result {
        let cloudIDs = account.cloudIDs
        let scopes: [String?] = cloudIDs.isEmpty ? [nil] : cloudIDs.map(Optional.some)
        let client = self.client

        let results = try await withThrowingTaskGroup(of: (Int, FeedPaginator.Result).self) { group in
            for (index, scope) in scopes.enumerated() {
                group.addTask {
                    let result = try await FeedPaginator.fetchAll { after in
                        try await client.myNotifications(credentials, after: after, flat: flat, readState: readState, cloudID: scope)
                    }
                    return (index, result)
                }
            }
            var collected: [(Int, FeedPaginator.Result)] = []
            for try await item in group { collected.append(item) }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }

        if results.count == 1 { return results[0] }
        return Self.merge(results)
    }

    static func merge(_ results: [FeedPaginator.Result]) -> FeedPaginator.Result {
        var order: [String] = []
        var byID: [String: NotificationHeadItemDTO] = [:]
        for result in results {
            for node in result.nodes {
                let id = node.headNotification.notificationId
                if byID[id] == nil { order.append(id) }
                byID[id] = node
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
        // Newest first; ties keep first-seen order.
        entries.sort { $0.date != $1.date ? $0.date > $1.date : $0.index < $1.index }
        let merged = entries.map(\.node)

        return FeedPaginator.Result(
            nodes: merged,
            unseenNotificationCount: results.reduce(0) { $0 + $1.unseenNotificationCount },
            hasMore: results.contains { $0.hasMore })
    }
}
