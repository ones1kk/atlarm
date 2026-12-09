import Foundation

/// Picks the URL to open for a notification (plan 2.5).
///
/// Order: `entity.url` → `content.url` → My Notifications. Only https URLs with a host and
/// without user info are accepted; anything else falls through to the next candidate.
public enum NotificationLinkResolver {
    public static let myNotificationsURL = URL(string: "https://home.atlassian.com/notifications")!

    public static func url(for n: AppNotification) -> URL {
        for candidate in [n.entity?.url, n.url] {
            if let url = safeURL(candidate) { return url }
        }
        return myNotificationsURL
    }

    public static func safeURL(_ string: String?) -> URL? {
        guard let string, let components = URLComponents(string: string),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url
        else { return nil }
        return url
    }
}
