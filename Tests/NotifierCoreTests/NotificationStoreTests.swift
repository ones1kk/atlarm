import Foundation
import Testing
@testable import NotifierCore

@MainActor
@Suite("NotificationStore")
struct NotificationStoreTests {
    let client = FakeAtlassianClient()
    let tokens = InMemoryTokenStore()
    let storage = InMemoryKeyValueStore()
    let presenter = FakePresenter()
    let opener = FakeLinkOpener()
    let clock = TestClock()

    final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.withLock { value } }
        func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
    }

    /// Store with one signed-in account.
    func makeStore(settings: AppSettings = .default, hints: [HostnameHint] = []) async throws -> NotificationStore {
        let accounts = AccountStore(client: client, tokenStore: tokens, storage: storage)
        try await accounts.login(username: "user@example.com", token: "t", siteHostname: testSiteHostname)
        if !hints.isEmpty {
            var account = accounts.accounts[0]
            account.hostnameHints = hints
            storage.set(try JSONEncoder().encode([account]), forKey: AccountStore.storageKey)
            let reloaded = AccountStore(client: client, tokenStore: tokens, storage: storage)
            return NotificationStore(accountStore: reloaded, client: client, presenter: presenter, linkOpener: opener,
                                     settings: settings, now: { [clock] in clock.now })
        }
        return NotificationStore(accountStore: accounts, client: client, presenter: presenter, linkOpener: opener,
                                 settings: settings, now: { [clock] in clock.now })
    }

    func ids(_ store: NotificationStore) -> [String] {
        store.feeds.flatMap(\.notifications).map(\.id)
    }

    func mutationCalls() -> [FakeAtlassianClient.Call] {
        client.calls.filter {
            switch $0 {
            case .markAsRead, .markAsUnread, .notificationIDs: true
            default: false
            }
        }
    }

    // MARK: Refresh

    @Test("Refresh fetches with flat=false and unread, assigns order")
    func refresh() async throws {
        client.setPages([page([makeItem(id: "n1"), makeItem(id: "n2")], cursor: nil)])
        let store = try await makeStore()
        let outcome = await store.refresh()

        #expect(outcome == RefreshOutcome(didRun: true, hadNetworkError: false))
        #expect(ids(store) == ["n1", "n2"])
        #expect(store.feeds[0].notifications.map(\.order) == [0, 1])
        #expect(store.hasCompletedInitialLoad)
        #expect(store.lastSuccessfulRefresh == clock.now)
        #expect(client.calls.contains(.myNotifications(after: nil, flat: false, readState: .unread, cloudID: testCloudID)))
        #expect(store.statusSnapshot == StatusSnapshot(count: 2, hasMore: false, hasAnyError: false, isOnline: true))
    }

    @Test("First refresh does not alert; the next one alerts only new notifications")
    func alerts() async throws {
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()
        #expect(presenter.presented.isEmpty)

        client.setPages([page([makeItem(id: "n2", message: "User C mentioned you"), makeItem(id: "n1")], cursor: nil)])
        await store.refresh()
        #expect(presenter.presented.map(\.title) == ["User C mentioned you"])
        #expect(presenter.presented.first?.threadIdentifier == "account-1")

        client.setPages([page([makeItem(id: "n3"), makeItem(id: "n4"), makeItem(id: "n2")], cursor: nil)])
        await store.refresh()
        #expect(presenter.presented.last?.body == "You have 2 notifications")
    }

    @Test("No alert when every account failed")
    func noAlertOnFailure() async throws {
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()
        client.pages[FakeAtlassianClient.key(testCloudID, nil)] = .failure(.server(status: 500))
        await store.refresh()
        #expect(presenter.presented.isEmpty)
        #expect(store.feeds[0].error == .unknown)
        #expect(store.globalError == .unknown)
    }

    @Test("Missing token is a bad-credentials error for that account")
    func missingToken() async throws {
        let store = try await makeStore()
        try tokens.deleteAll()
        await store.refresh()
        #expect(store.feeds[0].error == .badCredentials)
        #expect(store.globalError == .badCredentials)
        #expect(store.statusSnapshot.hasAnyError)
    }

    @Test("Network errors are reported so the scheduler can retry")
    func networkError() async throws {
        client.pages[FakeAtlassianClient.key(testCloudID, nil)] = .failure(.transport(.timedOut))
        let store = try await makeStore()
        let outcome = await store.refresh()
        #expect(outcome.hadNetworkError)
        #expect(store.feeds[0].error == .network)
    }

    @Test("Offline skips the refresh")
    func offline() async throws {
        let store = try await makeStore()
        store.isOnline = false
        #expect(await store.refresh() == .skipped)
        #expect(!client.calls.contains { if case .myNotifications = $0 { true } else { false } })
        #expect(store.globalError == .offline)
    }

    @Test("Rate-limited accounts are skipped until Retry-After, keeping previous data")
    func rateLimited() async throws {
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()

        client.pages[FakeAtlassianClient.key(testCloudID, nil)] = .failure(.rateLimited(retryAt: clock.now.addingTimeInterval(120)))
        await store.refresh()
        #expect(store.feeds[0].error == .rateLimited(until: clock.now.addingTimeInterval(120)))
        let fetchCount = client.calls.count

        clock.advance(60)
        await store.refresh()
        #expect(client.calls.count == fetchCount)
        #expect(store.feeds[0].error != nil)

        clock.advance(61)
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        await store.refresh()
        #expect(client.calls.count > fetchCount)
        #expect(store.feeds[0].error == nil)
    }

    @Test("Rate limit without Retry-After waits 60 seconds")
    func rateLimitedDefault() async throws {
        client.pages[FakeAtlassianClient.key(testCloudID, nil)] = .failure(.rateLimited(retryAt: nil))
        let store = try await makeStore()
        await store.refresh()
        let count = client.calls.count
        clock.advance(59)
        await store.refresh()
        #expect(client.calls.count == count)
        clock.advance(2)
        await store.refresh()
        #expect(client.calls.count > count)
    }

    // MARK: Read state

    @Test("Mark read removes the row immediately and calls MarkAsRead")
    func markReadRemoves() async throws {
        client.setPages([page([makeItem(id: "n1"), makeItem(id: "n2")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()

        let task = store.markRead([store.feeds[0].notifications[0]])
        #expect(ids(store) == ["n2"])
        await task.value
        #expect(ids(store) == ["n2"])
        #expect(mutationCalls() == [.markAsRead(ids: ["n1"], cloudID: testCloudID)])
        #expect(store.markFailures.isEmpty)
    }

    @Test("Mark read keeps the row when only unread are not fetched")
    func markReadKeeps() async throws {
        var settings = AppSettings.default
        settings.fetchOnlyUnreadNotifications = false
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore(settings: settings)
        await store.refresh()

        await store.markRead([store.feeds[0].notifications[0]]).value
        #expect(ids(store) == ["n1"])
        #expect(store.feeds[0].notifications[0].readState == .read)
    }

    @Test("Mark read keeps the row with delayNotificationState")
    func markReadDelayed() async throws {
        var settings = AppSettings.default
        settings.delayNotificationState = true
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore(settings: settings)
        await store.refresh()
        store.markRead([store.feeds[0].notifications[0]])
        #expect(store.feeds[0].notifications[0].readState == .read)
    }

    @Test("Group notifications resolve member ids before the mutation")
    func groupIDs() async throws {
        client.setPages([page([makeItem(id: "n1", groupId: "g1", groupSize: 3), makeItem(id: "n2")], cursor: nil)])
        client.groupIDs["g1"] = .success(["n1", "n11", "n12"])
        let store = try await makeStore()
        await store.refresh()

        await store.markRead(store.feeds[0].notifications).value
        #expect(mutationCalls() == [
            .notificationIDs(groupID: "g1", groupSize: 3, readState: .unread, cloudID: testCloudID),
            .markAsRead(ids: ["n1", "n11", "n12", "n2"], cloudID: testCloudID),
        ])
        #expect(ids(store).isEmpty)
    }

    @Test("A failed group lookup fails only that notification")
    func groupLookupFailure() async throws {
        client.setPages([page([makeItem(id: "n1", groupId: "g1", groupSize: 2), makeItem(id: "n2")], cursor: nil)])
        client.groupIDs["g1"] = .failure(.server(status: 500))
        let store = try await makeStore()
        await store.refresh()

        await store.markRead(store.feeds[0].notifications).value
        #expect(mutationCalls().last == .markAsRead(ids: ["n2"], cloudID: testCloudID))
        #expect(ids(store) == ["n1"])
        #expect(store.markFailures == ["n1": .unknown])
    }

    @Test("No mutation when a group resolves to zero ids")
    func emptyGroup() async throws {
        client.setPages([page([makeItem(id: "n1", groupId: "g1", groupSize: 2)], cursor: nil)])
        client.groupIDs["g1"] = .success([])
        let store = try await makeStore()
        await store.refresh()
        await store.markRead(store.feeds[0].notifications).value
        #expect(!mutationCalls().contains { if case .markAsRead = $0 { true } else { false } })
    }

    @Test("Notifications are split by cloudId and only the failed batch is rolled back")
    func batchesAndRollback() async throws {
        client.setPages([page([
            makeItem(id: "a", url: "https://ONE.example.com/browse/X-1"),
            makeItem(id: "b", url: "https://two.example.com/browse/Y-1"),
        ], cursor: nil)], cloudID: "cloud-1")
        client.setPages([page([
            makeItem(id: "c", url: "https://unknown.example.com/x"),
        ], cursor: nil)], cloudID: "cloud-2")
        client.failingMarkScopes = ["cloud-2"]
        let store = try await makeStore(hints: [
            HostnameHint(hostname: "one.example.com", cloudID: "cloud-1"),
            HostnameHint(hostname: "two.example.com", cloudID: "cloud-2"),
        ])
        await store.refresh()
        #expect(ids(store) == ["a", "b", "c"])

        await store.markRead(store.feeds[0].notifications).value
        let calls = mutationCalls()
        // a and b by URL host; c has an unknown host and goes to the site it was fetched from.
        #expect(calls.contains(.markAsRead(ids: ["a"], cloudID: "cloud-1")))
        #expect(calls.contains(.markAsRead(ids: ["b", "c"], cloudID: "cloud-2")))
        #expect(!calls.contains { if case .markAsRead(_, nil) = $0 { true } else { false } })
        #expect(ids(store) == ["b", "c"])
        #expect(store.feeds[0].notifications.allSatisfy { $0.readState == .unread })
        #expect(store.markFailures == ["b": .unknown, "c": .unknown])
    }

    @Test("Without a URL host match or fetch scope, read actions use the account's first site")
    func batchFallback() {
        var account = testAccount
        account.hostnameHints.append(HostnameHint(hostname: "two.example.com", cloudID: "cloud-2"))
        let n = makeNotification(id: "n1", url: "https://bitbucket.org/workspace/repo")
        let batches = NotificationStore.batchesByCloudID([n], account: account)
        #expect(batches.map(\.0) == [testCloudID])
    }

    @Test("An account without a resolved site fails with missingSite and makes no calls")
    func missingSite() async throws {
        let store = try await makeStore(hints: [HostnameHint(hostname: "example.atlassian.net", cloudID: nil)])
        let outcome = await store.refresh()
        #expect(outcome == RefreshOutcome(didRun: true, hadNetworkError: false))
        #expect(store.feeds.first?.error == .missingSite)
        #expect(store.globalError == .missingSite)
        #expect(!client.calls.contains { if case .myNotifications = $0 { true } else { false } })
    }

    @Test("Rollback restores the row at its original position")
    func rollbackPosition() async throws {
        client.setPages([page([makeItem(id: "n1"), makeItem(id: "n2"), makeItem(id: "n3")], cursor: nil)])
        client.markError = .transport(.timedOut)
        let store = try await makeStore()
        await store.refresh()
        await store.markRead([store.feeds[0].notifications[1]]).value
        #expect(ids(store) == ["n1", "n2", "n3"])
        #expect(store.markFailures == ["n2": .network])
    }

    @Test("Mark unread flips the state back")
    func markUnread() async throws {
        var settings = AppSettings.default
        settings.fetchOnlyUnreadNotifications = false
        client.setPages([page([makeItem(id: "n1", readState: .read, groupId: "g1", groupSize: 2)], cursor: nil)])
        client.groupIDs["g1"] = .success(["n1", "n9"])
        let store = try await makeStore(settings: settings)
        await store.refresh()
        await store.markUnread(store.feeds[0].notifications).value
        #expect(store.feeds[0].notifications[0].readState == .unread)
        #expect(mutationCalls() == [
            .notificationIDs(groupID: "g1", groupSize: 2, readState: nil, cloudID: testCloudID),
            .markAsUnread(ids: ["n1", "n9"], cloudID: testCloudID),
        ])
    }

    @Test("Mixed accounts are ignored")
    func mixedAccounts() async throws {
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()
        var other = store.feeds[0].notifications[0]
        other.accountKey = "other@example.com"
        await store.markRead([store.feeds[0].notifications[0], other]).value
        #expect(ids(store) == ["n1"])
        #expect(mutationCalls().isEmpty)
    }

    @Test("A refresh that finishes during a read action is discarded")
    func refreshDiscardedDuringMark() async throws {
        client.setPages([page([makeItem(id: "n1"), makeItem(id: "n2")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()

        let latch = Latch()
        client.notificationsGate = { await latch.wait() }
        let refreshing = Task { await store.refresh() }
        let arrived = await eventually { await latch.arrivals > 0 }
        #expect(arrived)

        await store.markRead([store.feeds[0].notifications[0]]).value
        await latch.open()
        let outcome = await refreshing.value

        #expect(outcome == .skipped)
        #expect(ids(store) == ["n2"])
    }

    @Test("Only one refresh runs at a time")
    func singleRefresh() async throws {
        let store = try await makeStore()
        let latch = Latch()
        client.notificationsGate = { await latch.wait() }
        let first = Task { await store.refresh() }
        let arrived = await eventually { await latch.arrivals > 0 }
        #expect(arrived)
        #expect(await store.refresh() == .skipped)
        await latch.open()
        #expect(await first.value.didRun)
    }

    // MARK: Open

    @Test("Opening marks read and opens the resolved URL in the foreground")
    func open() async throws {
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = try await makeStore()
        await store.refresh()
        store.open(store.feeds[0].notifications[0])
        #expect(opener.opened.map(\.0) == [URL(string: "https://example.atlassian.net/browse/PROJ-1")!])
        #expect(opener.opened.first?.1 == true)
        #expect(ids(store).isEmpty)
    }

    @Test("Removing an account drops its feed")
    func accountsChanged() async throws {
        let accounts = AccountStore(client: client, tokenStore: tokens, storage: storage)
        try await accounts.login(username: "user@example.com", token: "t", siteHostname: testSiteHostname)
        client.setPages([page([makeItem(id: "n1")], cursor: nil)])
        let store = NotificationStore(accountStore: accounts, client: client, presenter: presenter)
        await store.refresh()
        accounts.remove(accounts.accounts[0])
        store.accountsDidChange()
        #expect(store.feeds.isEmpty)
    }
}
