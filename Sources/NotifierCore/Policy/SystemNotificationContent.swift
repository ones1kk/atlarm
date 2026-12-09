import Foundation

/// Content of one macOS notification for newly arrived notifications (plan 2.11, 8.7).
public struct SystemNotificationContent: Sendable, Equatable {
    public var identifier: String
    public var title: String
    public var body: String
    /// Set only for a single notification. Clicking opens it; otherwise clicking opens the popover.
    public var url: URL?
    /// Groups banners per account.
    public var threadIdentifier: String

    public init(identifier: String, title: String, body: String, url: URL?, threadIdentifier: String) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.url = url
        self.threadIdentifier = threadIdentifier
    }

    /// nil when there is nothing to show.
    public static func make(
        for notifications: [AppNotification], accountID: String, appName: String,
        batchIdentifier: () -> String = { "batch-" + UUID().uuidString }
    ) -> SystemNotificationContent? {
        switch notifications.count {
        case 0:
            return nil
        case 1:
            let n = notifications[0]
            return SystemNotificationContent(
                identifier: n.id,
                title: n.message,
                body: ProductDisplayRules.systemNotificationBody(n),
                url: NotificationLinkResolver.url(for: n),
                threadIdentifier: accountID)
        default:
            let format = NSLocalizedString("You have %lld notifications", bundle: .main, comment: "System notification body for several new notifications")
            return SystemNotificationContent(
                identifier: batchIdentifier(),
                title: appName,
                body: String(format: format, notifications.count),
                url: nil,
                threadIdentifier: accountID)
        }
    }
}
