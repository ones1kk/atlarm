import Foundation

/// Converts API DTOs into `AppNotification` (plan 2.5).
public struct NotificationTransformer: Sendable {
    public let inference: ProductInference

    public init(inference: ProductInference = ProductInference()) {
        self.inference = inference
    }

    /// `cloudIDs` maps notification ids to the site they were fetched from.
    public func transform(
        _ items: [NotificationHeadItemDTO], accountKey: String, cloudIDs: [String: String] = [:]
    ) async -> [AppNotification] {
        var result: [AppNotification] = []
        result.reserveCapacity(items.count)
        for item in items {
            let product = await inference.infer(item.headNotification)
            result.append(Self.transform(
                item, accountKey: accountKey, product: product,
                cloudID: cloudIDs[item.headNotification.notificationId]))
        }
        return result
    }

    public static func transform(
        _ item: NotificationHeadItemDTO, accountKey: String, product: Product, cloudID: String? = nil
    ) -> AppNotification {
        let head = item.headNotification
        let content = head.content
        return AppNotification(
            id: head.notificationId,
            accountKey: accountKey,
            message: content.message,
            readState: head.readState,
            updatedAt: TimestampParser.parse(head.timestamp) ?? Date(timeIntervalSince1970: 0),
            type: content.type,
            url: content.url,
            path: content.path?.first.map(LinkedObject.init),
            entity: content.entity.map(LinkedObject.init),
            category: head.category,
            engagement: EngagementInference.infer(head),
            actor: NotificationActor(content.actor),
            product: product,
            group: NotificationGroup(
                id: item.groupId,
                size: item.groupSize,
                additionalActors: item.additionalActors.map(NotificationActor.init)),
            cloudID: cloudID)
    }
}

extension LinkedObject {
    init(_ dto: LinkedObjectDTO) {
        self.init(title: dto.title, url: dto.url, iconURL: dto.iconUrl)
    }
}

extension NotificationActor {
    init(_ dto: ActorDTO?) {
        self.init(displayName: dto?.displayName, avatarURL: dto?.avatarURL.flatMap(URL.init(string:)))
    }
}

/// ISO 8601 timestamps with or without fractional seconds.
public enum TimestampParser {
    public static func parse(_ value: String) -> Date? {
        if let date = try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(value, strategy: Date.ISO8601FormatStyle())
    }
}
