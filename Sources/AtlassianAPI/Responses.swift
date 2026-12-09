import Foundation

// Response DTOs. Nullability follows docs/plan.md Appendix A.5: only notificationId,
// timestamp, readState, category, content.type, content.message, groupId and groupSize
// are required. Everything else is optional so that schema drift does not break decoding.
// `bodyItems` is requested by the query but intentionally not declared here.

public enum ReadState: String, Sendable, Codable, CaseIterable {
    case read
    case unread

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // Unknown values are treated as unread instead of failing the whole page.
        self = ReadState(rawValue: raw) ?? .unread
    }
}

public enum NotificationCategory: String, Sendable, Codable, CaseIterable {
    case direct
    case watching

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NotificationCategory(rawValue: raw) ?? .direct
    }
}

public struct MeUser: Sendable, Equatable, Decodable {
    public var accountId: String
    public var name: String?
    public var picture: String?

    public init(accountId: String, name: String? = nil, picture: String? = nil) {
        self.accountId = accountId
        self.name = name
        self.picture = picture
    }
}

public struct ActorDTO: Sendable, Equatable, Decodable {
    public var displayName: String?
    public var avatarURL: String?

    public init(displayName: String? = nil, avatarURL: String? = nil) {
        self.displayName = displayName
        self.avatarURL = avatarURL
    }
}

public struct LinkedObjectDTO: Sendable, Equatable, Decodable {
    public var title: String?
    public var iconUrl: String?
    public var url: String?

    public init(title: String? = nil, iconUrl: String? = nil, url: String? = nil) {
        self.title = title
        self.iconUrl = iconUrl
        self.url = url
    }
}

public struct AnalyticsAttributeDTO: Sendable, Equatable, Decodable {
    public var key: String?
    public var value: String?

    public init(key: String?, value: String?) {
        self.key = key
        self.value = value
    }
}

public struct NotificationContentDTO: Sendable, Equatable, Decodable {
    public var type: String
    public var message: String
    public var url: String?
    public var entity: LinkedObjectDTO?
    public var path: [LinkedObjectDTO]?
    public var actor: ActorDTO?

    public init(
        type: String, message: String, url: String? = nil, entity: LinkedObjectDTO? = nil,
        path: [LinkedObjectDTO]? = nil, actor: ActorDTO? = nil
    ) {
        self.type = type
        self.message = message
        self.url = url
        self.entity = entity
        self.path = path
        self.actor = actor
    }
}

public struct NotificationItemDTO: Sendable, Equatable, Decodable {
    public var notificationId: String
    /// ISO 8601, with or without fractional seconds. Parsed in NotifierCore.
    public var timestamp: String
    public var readState: ReadState
    public var category: NotificationCategory
    public var content: NotificationContentDTO
    public var analyticsAttributes: [AnalyticsAttributeDTO]?

    public init(
        notificationId: String, timestamp: String, readState: ReadState, category: NotificationCategory,
        content: NotificationContentDTO, analyticsAttributes: [AnalyticsAttributeDTO]? = nil
    ) {
        self.notificationId = notificationId
        self.timestamp = timestamp
        self.readState = readState
        self.category = category
        self.content = content
        self.analyticsAttributes = analyticsAttributes
    }
}

public struct NotificationHeadItemDTO: Sendable, Equatable, Decodable {
    public var groupId: String
    public var groupSize: Int
    public var additionalActors: [ActorDTO]
    public var headNotification: NotificationItemDTO

    public init(groupId: String, groupSize: Int, additionalActors: [ActorDTO] = [], headNotification: NotificationItemDTO) {
        self.groupId = groupId
        self.groupSize = groupSize
        self.additionalActors = additionalActors
        self.headNotification = headNotification
    }

    enum CodingKeys: String, CodingKey {
        case groupId, groupSize, additionalActors, headNotification
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        groupId = try c.decode(String.self, forKey: .groupId)
        groupSize = try c.decode(Int.self, forKey: .groupSize)
        additionalActors = try c.decodeIfPresent([ActorDTO].self, forKey: .additionalActors) ?? []
        headNotification = try c.decode(NotificationItemDTO.self, forKey: .headNotification)
    }
}

/// One page of `MyNotifications`.
public struct NotificationFeedPage: Sendable, Equatable {
    public var unseenNotificationCount: Int
    /// Always `true` on the real API, even on the last page. Do not use it to stop paging.
    public var hasNextPage: Bool
    public var endCursor: String?
    public var nodes: [NotificationHeadItemDTO]

    public init(unseenNotificationCount: Int = 0, hasNextPage: Bool = true, endCursor: String?, nodes: [NotificationHeadItemDTO]) {
        self.unseenNotificationCount = unseenNotificationCount
        self.hasNextPage = hasNextPage
        self.endCursor = endCursor
        self.nodes = nodes
    }

    public static let empty = NotificationFeedPage(unseenNotificationCount: 0, hasNextPage: false, endCursor: nil, nodes: [])
}

// MARK: - Envelopes (internal)

struct GraphQLErrorDTO: Decodable {
    var message: String?
}

struct ErrorsEnvelope: Decodable {
    var errors: [GraphQLErrorDTO]?
}

struct DataEnvelope<T: Decodable>: Decodable {
    var data: T?
}

struct MeData: Decodable {
    struct Me: Decodable { var user: PartialMeUser? }
    struct PartialMeUser: Decodable {
        var accountId: String?
        var name: String?
        var picture: String?
    }
    var me: Me?
}

struct MyNotificationsData: Decodable {
    struct Notifications: Decodable {
        var unseenNotificationCount: Int?
        var notificationFeed: Feed?
    }
    struct Feed: Decodable {
        var pageInfo: PageInfo?
        var nodes: [NotificationHeadItemDTO]?
    }
    struct PageInfo: Decodable {
        var hasNextPage: Bool?
        var endCursor: String?
    }
    var notifications: Notifications?
}

struct GroupData: Decodable {
    struct Notifications: Decodable { var notificationGroup: Group? }
    struct Group: Decodable { var nodes: [Node]? }
    struct Node: Decodable {
        var notificationId: String
        var readState: ReadState?
    }
    var notifications: Notifications?
}

struct TenantContextsData: Decodable {
    struct TenantContext: Decodable {
        var cloudId: String?
        var hostName: String?
    }
    var tenantContexts: [TenantContext?]?
}

struct JiraProjectDTO: Decodable {
    var projectTypeKey: String?
}
