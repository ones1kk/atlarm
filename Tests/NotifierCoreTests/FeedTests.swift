import Foundation
import Testing
@testable import NotifierCore

private func items(_ prefix: String, _ count: Int) -> [NotificationHeadItemDTO] {
    (0..<count).map { makeItem(id: "\(prefix)\($0)") }
}

private func run(_ pages: [String?: NotificationFeedPage], cap: Int = FeedPaginator.maxNotificationsPerAccount) async throws -> (FeedPaginator.Result, [String?]) {
    var requested: [String?] = []
    let result = try await FeedPaginator.fetchAll(cap: cap) { after in
        requested.append(after)
        return pages[after] ?? .empty
    }
    return (result, requested)
}

@Suite("FeedPaginator")
struct FeedPaginatorTests {
    @Test("Stops on an empty page even though hasNextPage is true")
    func emptyPage() async throws {
        let (result, requested) = try await run([
            nil: page(items("a", 2), cursor: "c1"),
            "c1": page([], cursor: "c2"),
        ])
        #expect(result.nodes.count == 2)
        #expect(requested == [nil, "c1"])
        #expect(result.hasMore == false)
    }

    @Test("Stops when the cursor is missing")
    func missingCursor() async throws {
        let (result, requested) = try await run([nil: page(items("a", 3), cursor: nil)])
        #expect(result.nodes.count == 3)
        #expect(requested == [nil])
    }

    @Test("Stops when the cursor does not advance")
    func sameCursor() async throws {
        let (result, requested) = try await run([
            nil: page(items("a", 1), cursor: "c1"),
            "c1": page(items("b", 1), cursor: "c1"),
        ])
        #expect(result.nodes.count == 2)
        #expect(requested == [nil, "c1"])
    }

    @Test("Stops when the cursor was already seen")
    func seenCursor() async throws {
        let (result, requested) = try await run([
            nil: page(items("a", 1), cursor: "c1"),
            "c1": page(items("b", 1), cursor: "c2"),
            "c2": page(items("c", 1), cursor: "c1"),
        ])
        #expect(result.nodes.count == 3)
        #expect(requested == [nil, "c1", "c2"])
    }

    @Test("A short page (99) is not the end")
    func shortPage() async throws {
        let (result, requested) = try await run([
            nil: page(items("a", 99), cursor: "c1"),
            "c1": page(items("b", 5), cursor: "c2"),
        ])
        #expect(result.nodes.count == 104)
        #expect(requested == [nil, "c1", "c2"])
    }

    @Test("Reaching the cap sets hasMore")
    func cap() async throws {
        let (result, requested) = try await run([
            nil: page(items("a", 100), cursor: "c1"),
            "c1": page(items("b", 100), cursor: "c2"),
        ], cap: 150)
        #expect(result.nodes.count == 200)
        #expect(result.hasMore)
        #expect(requested == [nil, "c1"])
    }

    @Test("999 notifications stop paging with hasMore")
    func defaultCap() async throws {
        var pages: [String?: NotificationFeedPage] = [:]
        var after: String? = nil
        for i in 0..<12 {
            let next = "c\(i + 1)"
            pages[after] = page(items("p\(i)-", 100), cursor: next)
            after = next
        }
        let (result, requested) = try await run(pages)
        #expect(result.nodes.count == 1000)
        #expect(result.hasMore)
        #expect(requested.count == 10)
    }

    @Test("Unseen count comes from the last page")
    func unseen() async throws {
        let (result, _) = try await run([
            nil: page(items("a", 1), cursor: "c1", unseen: 5),
            "c1": page([], cursor: nil, unseen: 7),
        ])
        #expect(result.unseenNotificationCount == 7)
    }
}

@Suite("AccountFeedFetcher")
struct AccountFeedFetcherTests {
    @Test("One site: one routed fetch with the given flat and readState, server order kept")
    func singleSite() async throws {
        let client = FakeAtlassianClient()
        client.setPages([page([
            makeItem(id: "n1", timestamp: "2026-12-08T08:00:00Z"),
            makeItem(id: "n2", timestamp: "2026-12-08T09:00:00Z"),
        ], cursor: nil)])
        let result = try await AccountFeedFetcher(client: client)
            .fetch(account: testAccount, credentials: testCredentials, flat: false, readState: .unread)
        #expect(result.nodes.map(\.headNotification.notificationId) == ["n1", "n2"])
        #expect(result.cloudIDByNotificationID == ["n1": testCloudID, "n2": testCloudID])
        #expect(client.calls == [.myNotifications(after: nil, flat: false, readState: .unread, cloudID: testCloudID)])
    }

    @Test("No resolved site: fails without calling the API", arguments: [
        [HostnameHint](),
        [HostnameHint(hostname: "example.atlassian.net", cloudID: nil)],
    ])
    func noSite(hints: [HostnameHint]) async throws {
        let client = FakeAtlassianClient()
        var account = testAccount
        account.hostnameHints = hints
        await #expect(throws: AccountFeedFetcherError.noResolvedSite) {
            _ = try await AccountFeedFetcher(client: client).fetch(account: account, credentials: testCredentials, flat: false, readState: nil)
        }
        #expect(client.calls.isEmpty)
        #expect(FeedError(AccountFeedFetcherError.noResolvedSite as Error) == .missingSite)
    }

    @Test("Two hints: parallel scoped fetches merged, de-duplicated and sorted")
    func merged() async throws {
        let client = FakeAtlassianClient()
        client.setPages([page([
            makeItem(id: "a", timestamp: "2026-12-08T10:00:00Z", message: "first scope"),
            makeItem(id: "shared", timestamp: "2026-12-08T08:00:00Z", message: "from scope 1"),
        ], cursor: nil, unseen: 2)], cloudID: "cloud-1")
        client.setPages([page([
            makeItem(id: "b", timestamp: "2026-12-08T11:00:00.500Z"),
            makeItem(id: "shared", timestamp: "2026-12-08T08:00:00Z", message: "from scope 2"),
        ], cursor: nil, unseen: 3)], cloudID: "cloud-2")

        var account = testAccount
        account.hostnameHints = [
            HostnameHint(hostname: "one.example.com", cloudID: "cloud-1"),
            HostnameHint(hostname: "two.example.com", cloudID: "cloud-2"),
        ]
        let result = try await AccountFeedFetcher(client: client).fetch(account: account, credentials: testCredentials, flat: false, readState: .unread)

        #expect(result.nodes.map(\.headNotification.notificationId) == ["b", "a", "shared"])
        #expect(result.nodes.last?.headNotification.content.message == "from scope 2")
        #expect(result.cloudIDByNotificationID == ["a": "cloud-1", "b": "cloud-2", "shared": "cloud-2"])
        #expect(result.unseenNotificationCount == 5)
        #expect(Set(client.calls.compactMap { call -> String? in
            if case let .myNotifications(_, _, _, cloudID) = call { return cloudID }
            return nil
        }) == ["cloud-1", "cloud-2"])
    }

    @Test("hasMore is true when any scope has more")
    func hasMore() {
        let merged = AccountFeedFetcher.merge([
            ("cloud-1", FeedPaginator.Result(nodes: [], unseenNotificationCount: 0, hasMore: false)),
            ("cloud-2", FeedPaginator.Result(nodes: [], unseenNotificationCount: 0, hasMore: true)),
        ])
        #expect(merged.hasMore)
    }

    @Test("A failing scope fails the account")
    func failure() async throws {
        let client = FakeAtlassianClient()
        client.pages[FakeAtlassianClient.key(testCloudID, nil)] = .failure(.graphQL(messages: ["x"]))
        await #expect(throws: APIError.graphQL(messages: ["x"])) {
            _ = try await AccountFeedFetcher(client: client).fetch(account: testAccount, credentials: testCredentials, flat: false, readState: nil)
        }
    }
}
