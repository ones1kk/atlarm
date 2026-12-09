import Foundation

public enum ActorKind: String, Sendable, Codable, CaseIterable {
    case user
    case rovo
    case automation
}

public enum Engagement: String, Sendable, Codable, CaseIterable {
    case mention
    case comment
    case reaction
}

public enum AvatarShape: Sendable, Equatable {
    case circle
    case square
}

/// `entity` or `path[0]` of a notification.
public struct LinkedObject: Sendable, Equatable {
    public var title: String?
    public var url: String?
    public var iconURL: String?

    public init(title: String? = nil, url: String? = nil, iconURL: String? = nil) {
        self.title = title
        self.url = url
        self.iconURL = iconURL
    }
}

public struct NotificationActor: Sendable, Equatable {
    public var displayName: String?
    public var avatarURL: URL?

    public init(displayName: String? = nil, avatarURL: URL? = nil) {
        self.displayName = displayName
        self.avatarURL = avatarURL
    }
}

public struct NotificationGroup: Sendable, Equatable {
    public var id: String
    public var size: Int
    public var additionalActors: [NotificationActor]

    public init(id: String, size: Int, additionalActors: [NotificationActor] = []) {
        self.id = id
        self.size = size
        self.additionalActors = additionalActors
    }

    /// The server groups notifications by title when `flat` is false.
    public var isGroup: Bool { size > 1 }
}

/// Screen model of one notification (plan 2.5).
public struct AppNotification: Sendable, Equatable, Identifiable {
    public var id: String
    /// Storage key of the owning account (lower-cased username).
    public var accountKey: String
    public var message: String
    public var readState: ReadState
    public var updatedAt: Date
    public var type: String
    /// `content.url` as sent by the API. Use `NotificationLinkResolver` to open it.
    public var url: String?
    public var path: LinkedObject?
    public var entity: LinkedObject?
    public var category: NotificationCategory
    /// Nil when neither the structured fields nor the English message rules decide it.
    public var engagement: Engagement?
    public var actor: NotificationActor
    public var product: Product
    public var group: NotificationGroup
    /// cloudId of the site the notification was fetched from. Read actions are routed there
    /// when the URL host does not match one of the account's sites.
    public var cloudID: String?
    /// Stable display order assigned right after a fetch (plan 2.9).
    public var order: Int

    public init(
        id: String, accountKey: String, message: String, readState: ReadState = .unread, updatedAt: Date,
        type: String = "", url: String? = nil, path: LinkedObject? = nil, entity: LinkedObject? = nil,
        category: NotificationCategory = .direct, engagement: Engagement? = nil, actor: NotificationActor = NotificationActor(),
        product: Product = .atlassian, group: NotificationGroup? = nil, cloudID: String? = nil, order: Int = 0
    ) {
        self.id = id
        self.accountKey = accountKey
        self.message = message
        self.readState = readState
        self.updatedAt = updatedAt
        self.type = type
        self.url = url
        self.path = path
        self.entity = entity
        self.category = category
        self.engagement = engagement
        self.actor = actor
        self.product = product
        self.group = group ?? NotificationGroup(id: id, size: 1)
        self.cloudID = cloudID
        self.order = order
    }
}
