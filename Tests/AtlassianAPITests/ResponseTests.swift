import Foundation
import Testing
@testable import AtlassianAPI

@Suite("Response handling")
struct ResponseTests {
    @Test("Me decodes accountId, name and picture")
    func me() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("me")) }
        let user = try await stub.client.me(credentials)
        #expect(user == MeUser(
            accountId: "000000:00000000-0000-0000-0000-000000000001",
            name: "User A",
            picture: "https://example.com/avatar.png"))
    }

    @Test("Me without accountId fails")
    func meMissingAccountID() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("me-missing-account-id")) }
        await #expect(throws: APIError.decoding("me.user.accountId is missing")) {
            _ = try await stub.client.me(credentials)
        }
    }

    @Test("MyNotifications decodes a captured, anonymized page (Phase 0, routed fetch)")
    func capturedPage() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("my-notifications-page1")) }
        let page = try await stub.client.myNotifications(
            credentials, after: nil, flat: false, readState: nil, cloudID: "00000000-0000-0000-0000-00000000c10d")

        #expect(page.unseenNotificationCount == 42)
        #expect(page.hasNextPage)
        #expect(page.endCursor == page.nodes.last?.headNotification.notificationId)
        #expect(page.nodes.count == 5)
        #expect(page.nodes.map(\.groupSize) == [22, 14, 20, 18, 16])
        #expect(page.nodes.map(\.headNotification.content.type) == ["created", "created", "updated", "mentioned", "updated"])
        #expect(page.nodes.map(\.headNotification.category) == [.watching, .direct, .direct, .direct, .watching])

        let first = page.nodes[0]
        #expect(first.groupId == "ari:cloud:jira:00000000-0000-0000-0000-00000000c10d:issue/10001")
        #expect(first.additionalActors.count == 4)
        #expect(first.headNotification.timestamp == "2026-12-02T04:21:31.327Z")
        #expect(first.headNotification.content.path?.first?.title == "PROJ-1")
        #expect(first.headNotification.content.path?.first?.iconUrl == nil)
        #expect(first.headNotification.content.actor?.displayName == "User B")

        // A site-relative icon URL, as sent by the API.
        #expect(page.nodes[3].headNotification.content.entity?.iconUrl?.hasPrefix("/rest/") == true)

        // No subProduct: Jira notifications need the project type lookup (plan 2.6).
        let keys = first.headNotification.analyticsAttributes?.compactMap(\.key) ?? []
        #expect(keys == ["messageTemplateId", "messageTriggerId", "cloudId", "objectResourceId",
                         "registrationProduct", "registrationName", "registrationOwner", "servedBy"])
        let templates = page.nodes.map { node in
            node.headNotification.analyticsAttributes?.first { $0.key == "messageTemplateId" }?.value
        }
        #expect(templates == ["jira-issue-comment", "jira-issue-comment", "jira-issue-update", "jira-issue-mention", "jira-issue-update"])
    }

    @Test("MyNotifications decodes null fields and unknown enum values")
    func edgeCasePage() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("my-notifications-edge-cases")) }
        let page = try await stub.client.myNotifications(credentials, after: nil, flat: false, readState: .unread, cloudID: nil)

        #expect(page.unseenNotificationCount == 3)
        #expect(page.endCursor == "cursor-1")
        #expect(page.nodes.count == 3)

        let group = page.nodes[0]
        #expect(group.groupSize == 3)
        #expect(group.additionalActors.map(\.displayName) == ["User B", "User C"])
        #expect(group.headNotification.timestamp == "2026-12-08T10:15:30.123Z")
        #expect(group.headNotification.content.path?.first?.title == "PROJ-1")
        #expect(group.headNotification.analyticsAttributes?.first == AnalyticsAttributeDTO(key: "registrationProduct", value: "jira"))

        let nulls = page.nodes[2]
        #expect(nulls.additionalActors.isEmpty)
        #expect(nulls.headNotification.readState == .unread)
        #expect(nulls.headNotification.category == .direct)
        #expect(nulls.headNotification.content.url == nil)
        #expect(nulls.headNotification.content.entity == nil)
        #expect(nulls.headNotification.content.path == nil)
        #expect(nulls.headNotification.content.actor?.displayName == nil)
        #expect(nulls.headNotification.analyticsAttributes == nil)
    }

    @Test("Empty page (captured from an unscoped fetch on a tenant that needs routing)")
    func emptyPage() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("my-notifications-empty")) }
        let page = try await stub.client.myNotifications(credentials, after: nil, flat: false, readState: nil, cloudID: nil)
        #expect(page.nodes.isEmpty)
        #expect(page.endCursor == nil)
        #expect(page.unseenNotificationCount == 0)
        #expect(!page.hasNextPage)
    }

    @Test("Group notification IDs")
    func group() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("group")) }
        let ids = try await stub.client.notificationIDs(credentials, groupID: "group-0001", groupSize: 3, readState: nil, cloudID: nil)
        #expect(ids == ["notification-0001", "notification-0011", "notification-0012"])
    }

    @Test("Mark as read succeeds on 200 without errors")
    func mark() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("mark-as-read")) }
        try await stub.client.markAsRead(credentials, ids: ["notification-0001"], cloudID: nil)
    }

    @Test("Cloud IDs for a host name (captured)")
    func cloudIDs() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("cloud-ids")) }
        let ids = try await stub.client.cloudIDs(credentials, hostnames: ["example.atlassian.net"])
        #expect(ids == ["example.atlassian.net": "00000000-0000-0000-0000-00000000c10d"])
    }

    @Test("Cloud IDs are keyed by lower-cased hostname and skip nulls")
    func cloudIDEdgeCases() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("cloud-ids-edge-cases")) }
        let ids = try await stub.client.cloudIDs(credentials, hostnames: ["example.atlassian.net"])
        #expect(ids == ["example.atlassian.net": "00000000-0000-0000-0000-00000000c10d"])
    }

    @Test("Jira project type")
    func jiraProject() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("jira-project")) }
        let type = try await stub.client.jiraProjectType(credentials, cloudID: "c", projectKey: "PROJ")
        #expect(type == "service_desk")
    }

    @Test("HTTP 200 with errors is a GraphQL error")
    func graphQLErrors() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("graphql-errors")) }
        await #expect(throws: APIError.graphQL(messages: ["Sample error message"])) {
            _ = try await stub.client.myNotifications(credentials, after: nil, flat: false, readState: nil, cloudID: nil)
        }
    }

    @Test("401, 403 and 404 are unauthorized", arguments: [401, 403, 404])
    func unauthorized(status: Int) async throws {
        let stub = makeStubbedClient { respond($0, status: status, body: Data()) }
        await #expect(throws: APIError.unauthorized(status: status)) {
            _ = try await stub.client.me(credentials)
        }
    }

    @Test("Other statuses are server errors", arguments: [400, 500, 503])
    func server(status: Int) async throws {
        let stub = makeStubbedClient { respond($0, status: status, body: Data("oops".utf8)) }
        await #expect(throws: APIError.server(status: status)) {
            _ = try await stub.client.me(credentials)
        }
    }

    @Test("429 carries Retry-After in all three formats", arguments: [
        ("120", Date(timeIntervalSince1970: 1_700_000_120)),
        ("2021-05-10T11:00Z", Date(timeIntervalSince1970: 1_620_644_400)),
        ("Wed, 21 Oct 2015 07:28:00 GMT", Date(timeIntervalSince1970: 1_445_412_480)),
    ])
    func rateLimited(header: String, expected: Date) async throws {
        let stub = makeStubbedClient { respond($0, status: 429, headers: ["Retry-After": header], body: Data()) }
        await #expect(throws: APIError.rateLimited(retryAt: expected)) {
            _ = try await stub.client.me(credentials)
        }
    }

    @Test("429 without Retry-After")
    func rateLimitedWithoutHeader() async throws {
        let stub = makeStubbedClient { respond($0, status: 429, body: Data()) }
        await #expect(throws: APIError.rateLimited(retryAt: nil)) {
            _ = try await stub.client.me(credentials)
        }
    }

    @Test("Broken JSON is a decoding error")
    func brokenJSON() async throws {
        let stub = makeStubbedClient { respond($0, body: Data("{not json".utf8)) }
        await #expect {
            _ = try await stub.client.myNotifications(credentials, after: nil, flat: false, readState: nil, cloudID: nil)
        } throws: { error in
            if case .decoding = error as? APIError { return true }
            return false
        }
    }

    @Test("Offline is a transport error")
    func offline() async throws {
        let stub = makeStubbedClient { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: APIError.transport(.notConnectedToInternet)) {
            _ = try await stub.client.me(credentials)
        }
    }
}

@Suite("Retry-After parsing")
struct RetryAfterTests {
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func seconds() { #expect(RetryAfter.parse("30", now: now) == now.addingTimeInterval(30)) }
    @Test func isoWithSeconds() {
        #expect(RetryAfter.parse("2021-05-10T11:00:30Z", now: now) == Date(timeIntervalSince1970: 1_620_644_430))
    }
    @Test func isoWithFraction() {
        #expect(RetryAfter.parse("2021-05-10T11:00:30.500+00:00", now: now) == Date(timeIntervalSince1970: 1_620_644_430.5))
    }
    @Test func garbage() {
        #expect(RetryAfter.parse("soon", now: now) == nil)
        #expect(RetryAfter.parse(nil, now: now) == nil)
        #expect(RetryAfter.parse("", now: now) == nil)
    }
}
