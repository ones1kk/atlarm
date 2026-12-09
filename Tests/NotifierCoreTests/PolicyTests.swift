import Foundation
import Testing
@testable import NotifierCore

@Suite("StatusPresentation")
struct StatusPresentationTests {
    func snap(_ count: Int, more: Bool = false, error: Bool = false, online: Bool = true) -> StatusSnapshot {
        StatusSnapshot(count: count, hasMore: more, hasAnyError: error, isOnline: online)
    }

    @Test("Title")
    func title() {
        #expect(StatusPresentation.title(snap(3), showCount: true) == "3")
        #expect(StatusPresentation.title(snap(999, more: true), showCount: true) == "999+")
        #expect(StatusPresentation.title(snap(3), showCount: false) == "")
        #expect(StatusPresentation.title(snap(0), showCount: true) == "")
        #expect(StatusPresentation.title(snap(3, error: true), showCount: true) == "")
        #expect(StatusPresentation.title(snap(3, online: false), showCount: true) == "")
    }

    @Test("Icon precedence: error, offline, active, idle")
    func icon() {
        #expect(StatusPresentation.icon(snap(3, error: true, online: false), useUnreadActiveIcon: true) == .error)
        #expect(StatusPresentation.icon(snap(3, online: false), useUnreadActiveIcon: true) == .offline)
        #expect(StatusPresentation.icon(snap(3), useUnreadActiveIcon: true) == .active)
        #expect(StatusPresentation.icon(snap(3), useUnreadActiveIcon: false) == .idle)
        #expect(StatusPresentation.icon(snap(0), useUnreadActiveIcon: true) == .idle)
    }
}

@Suite("NewNotificationDetector")
struct NewNotificationDetectorTests {
    @Test("First fetch is a baseline, later fetches report only new ids")
    func detect() {
        var detector = NewNotificationDetector()
        #expect(detector.detect(accountKey: "a", notifications: [makeNotification(id: "1"), makeNotification(id: "2")]).isEmpty)
        let new = detector.detect(accountKey: "a", notifications: [makeNotification(id: "3"), makeNotification(id: "1")])
        #expect(new.map(\.id) == ["3"])
        #expect(detector.detect(accountKey: "a", notifications: [makeNotification(id: "3")]).isEmpty)
    }

    @Test("Accounts have separate baselines")
    func perAccount() {
        var detector = NewNotificationDetector()
        _ = detector.detect(accountKey: "a", notifications: [makeNotification(id: "1")])
        #expect(detector.detect(accountKey: "b", notifications: [makeNotification(id: "2")]).isEmpty)
        detector.forget(accountKey: "a")
        #expect(detector.detect(accountKey: "a", notifications: [makeNotification(id: "9")]).isEmpty)
    }
}

@Suite("Ordering and grouping")
struct OrderingTests {
    @Test("Product grouping keeps first-seen order or sorts by type string")
    func grouping() {
        let list = [makeNotification(id: "1", product: .jira), makeNotification(id: "2", product: .confluence),
                    makeNotification(id: "3", product: .jira), makeNotification(id: "4", product: .bitbucket)]
        #expect(ProductGrouping.group(list, alphabetical: false).map(\.product) == [.jira, .confluence, .bitbucket])
        #expect(ProductGrouping.group(list, alphabetical: false)[0].notifications.map(\.id) == ["1", "3"])
        #expect(ProductGrouping.group(list, alphabetical: true).map(\.product) == [.bitbucket, .confluence, .jira])
    }

    @Test("Order follows accounts, then product groups, then server order")
    func order() {
        var feeds = [
            AccountFeed(account: Account(id: "1", username: "a@example.com"), notifications: [
                makeNotification(id: "a1", product: .jira), makeNotification(id: "a2", product: .confluence), makeNotification(id: "a3", product: .jira),
            ]),
            AccountFeed(account: Account(id: "2", username: "b@example.com"), notifications: [makeNotification(id: "b1")]),
        ]
        var plain = feeds
        OrderStabilizer.assignOrder(&plain, groupByProduct: false, alphabetical: false)
        #expect(plain.flatMap(\.notifications).map(\.id) == ["a1", "a2", "a3", "b1"])
        #expect(plain.flatMap(\.notifications).map(\.order) == [0, 1, 2, 3])

        OrderStabilizer.assignOrder(&feeds, groupByProduct: true, alphabetical: false)
        #expect(feeds[0].notifications.map(\.id) == ["a1", "a3", "a2"])
        #expect(feeds.flatMap(\.notifications).map(\.order) == [0, 1, 2, 3])
    }
}

@Suite("SystemNotificationContent")
struct SystemNotificationContentTests {
    @Test("One notification: message as title, footer and entity as body, URL to open")
    func single() {
        let n = makeNotification(id: "n1", message: "User B mentioned you", product: .jira,
                                 entity: LinkedObject(title: "Sample issue title", url: "https://example.atlassian.net/browse/PROJ-1"),
                                 path: LinkedObject(title: "PROJ-1"))
        let content = SystemNotificationContent.make(for: [n], accountID: "account-1", appName: "Atlarm")
        #expect(content == SystemNotificationContent(
            identifier: "n1", title: "User B mentioned you", body: "PROJ-1: Sample issue title",
            url: URL(string: "https://example.atlassian.net/browse/PROJ-1"), threadIdentifier: "account-1"))
    }

    @Test("Several notifications: app name and count, no URL")
    func batch() {
        let content = SystemNotificationContent.make(
            for: [makeNotification(id: "1"), makeNotification(id: "2")], accountID: "a", appName: "Atlarm", batchIdentifier: { "batch-x" })
        #expect(content == SystemNotificationContent(identifier: "batch-x", title: "Atlarm", body: "You have 2 notifications", url: nil, threadIdentifier: "a"))
    }

    @Test("Nothing new")
    func none() {
        #expect(SystemNotificationContent.make(for: [], accountID: "a", appName: "Atlarm") == nil)
    }
}

@Suite("FeedError")
struct FeedErrorTests {
    @Test("Maps API errors (plan 2.13, 3.2)")
    func mapping() {
        #expect(FeedError(APIError.unauthorized(status: 403)) == .badCredentials)
        #expect(FeedError(APIError.graphQL(messages: [])) == .badRequest)
        #expect(FeedError(APIError.transport(.notConnectedToInternet)) == .offline)
        #expect(FeedError(APIError.transport(.timedOut)) == .network)
        #expect(FeedError(APIError.server(status: 502)) == .unknown)
        #expect(FeedError(APIError.decoding("x")) == .unknown)
        #expect(FeedError(APIError.rateLimited(retryAt: nil)) == .rateLimited(until: nil))
        #expect(FeedError(TestFailure()) == .unknown)
    }
}

@Suite("MainWindowPolicy")
struct MainWindowPolicyTests {
    @Test("Opens the window at launch only when no account is signed in")
    func atLaunch() {
        #expect(MainWindowPolicy.showsAtLaunch(accountCount: 0))
        #expect(!MainWindowPolicy.showsAtLaunch(accountCount: 1))
        #expect(!MainWindowPolicy.showsAtLaunch(accountCount: 3))
    }
}
