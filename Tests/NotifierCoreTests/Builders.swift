import Foundation
@testable import NotifierCore

/// Builds a head item DTO with sensible defaults.
func makeItem(
    id: String,
    timestamp: String = "2026-12-08T10:00:00Z",
    message: String = "User B mentioned you",
    url: String? = "https://example.atlassian.net/browse/PROJ-1",
    entity: LinkedObjectDTO? = LinkedObjectDTO(title: "Sample issue title", url: "https://example.atlassian.net/browse/PROJ-1"),
    path: [LinkedObjectDTO]? = [LinkedObjectDTO(title: "PROJ-1", url: "https://example.atlassian.net/browse/PROJ-1")],
    actor: ActorDTO? = ActorDTO(displayName: "User B"),
    readState: ReadState = .unread,
    category: NotificationCategory = .direct,
    attributes: [AnalyticsAttributeDTO]? = [.init(key: "registrationProduct", value: "jira"), .init(key: "subProduct", value: "software")],
    groupId: String? = nil,
    groupSize: Int = 1,
    additionalActors: [ActorDTO] = []
) -> NotificationHeadItemDTO {
    NotificationHeadItemDTO(
        groupId: groupId ?? "group-\(id)",
        groupSize: groupSize,
        additionalActors: additionalActors,
        headNotification: NotificationItemDTO(
            notificationId: id,
            timestamp: timestamp,
            readState: readState,
            category: category,
            content: NotificationContentDTO(type: "sample", message: message, url: url, entity: entity, path: path, actor: actor),
            analyticsAttributes: attributes))
}

func makeNotification(
    id: String = "n1",
    accountKey: String = "user@example.com",
    message: String = "User B mentioned you",
    product: Product = .jira,
    url: String? = nil,
    entity: LinkedObject? = nil,
    path: LinkedObject? = nil,
    actorName: String? = "User B",
    readState: ReadState = .unread,
    group: NotificationGroup? = nil,
    updatedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
    order: Int = 0
) -> AppNotification {
    AppNotification(
        id: id, accountKey: accountKey, message: message, readState: readState, updatedAt: updatedAt,
        url: url, path: path, entity: entity, actor: NotificationActor(displayName: actorName),
        product: product, group: group, order: order)
}

func page(_ nodes: [NotificationHeadItemDTO], cursor: String?, unseen: Int = 0) -> NotificationFeedPage {
    NotificationFeedPage(unseenNotificationCount: unseen, hasNextPage: true, endCursor: cursor, nodes: nodes)
}

let testSiteHostname = "example.atlassian.net"
let testCloudID = "cloud-1"
let testAccount = Account(
    id: "account-1", username: "user@example.com", name: "User A",
    hostnameHints: [HostnameHint(hostname: testSiteHostname, cloudID: testCloudID)])
let testCredentials = Credentials(username: "user@example.com", token: "test-token")
