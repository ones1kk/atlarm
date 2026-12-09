import Foundation

/// Fetches every page of one scope (plan 2.4).
///
/// `pageInfo.hasNextPage` is always true on the real API and short pages can be followed by
/// more pages, so neither is used to stop. Paging stops when a page is empty, the account cap
/// is reached, the cursor is missing, the cursor did not advance, or the cursor was seen before.
public enum FeedPaginator {
    public static let maxNotificationsPerAccount = 999

    public struct Result: Sendable, Equatable {
        public var nodes: [NotificationHeadItemDTO]
        public var unseenNotificationCount: Int
        public var hasMore: Bool

        public init(nodes: [NotificationHeadItemDTO], unseenNotificationCount: Int, hasMore: Bool) {
            self.nodes = nodes
            self.unseenNotificationCount = unseenNotificationCount
            self.hasMore = hasMore
        }
    }

    public static func fetchAll(
        cap: Int = maxNotificationsPerAccount,
        fetchPage: (_ after: String?) async throws -> NotificationFeedPage
    ) async throws -> Result {
        var nodes: [NotificationHeadItemDTO] = []
        var unseen = 0
        var hasMore = false
        var seenCursors = Set<String>()
        var after: String? = nil

        while true {
            let page = try await fetchPage(after)
            unseen = page.unseenNotificationCount
            nodes.append(contentsOf: page.nodes)

            let reachedCap = nodes.count >= cap
            hasMore = reachedCap && !page.nodes.isEmpty

            guard !page.nodes.isEmpty, !reachedCap,
                  let next = page.endCursor, next != after, !seenCursors.contains(next)
            else { break }
            seenCursors.insert(next)
            after = next
        }
        return Result(nodes: nodes, unseenNotificationCount: unseen, hasMore: hasMore)
    }
}
