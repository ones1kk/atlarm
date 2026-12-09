import Foundation

public enum OpenLinksMode: String, Sendable, Codable {
    case foreground
    case background
}

/// Settings from plan 2.15 with the 3.2 changes applied.
///
/// Phase 1 has no settings screen and uses `AppSettings.default` as constants.
/// Phase 2 replaces this with a persisted `SettingsStore`.
public struct AppSettings: Sendable, Equatable, Codable {
    public var markAsReadOnOpen = true
    public var delayNotificationState = false
    public var fetchOnlyUnreadNotifications = true
    public var groupNotificationsByProduct = false
    public var groupNotificationsByProductAlphabetically = false
    public var groupNotificationsByTitle = true
    public var showNotificationsCountInTray = true
    public var useUnreadActiveIcon = true
    public var openLinks = OpenLinksMode.foreground
    public var showSystemNotifications = true

    public init() {}

    public static let `default` = AppSettings()

    /// `readState` variable for MyNotifications and group lookups.
    public var fetchReadState: ReadState? { fetchOnlyUnreadNotifications ? .unread : nil }

    /// Server-side grouping by title means `flat: false`.
    public var flat: Bool { !groupNotificationsByTitle }
}
