import Foundation

// Protocols implemented by NotifierPlatform (or by fakes in tests).

/// API token storage. Keys are lower-cased usernames.
public protocol TokenStore: Sendable {
    /// Returns nil when there is no item. Throws on other storage errors.
    func token(for username: String) throws -> String?
    /// Updates the item when it exists, otherwise adds it.
    func setToken(_ token: String, for username: String) throws
    func deleteToken(for username: String) throws
    func deleteAll() throws
}

/// UserDefaults abstraction. `UserDefaults` conforms as-is.
public protocol KeyValueStoring: AnyObject {
    func data(forKey defaultName: String) -> Data?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

/// Opens URLs in the default browser.
@MainActor
public protocol LinkOpening: AnyObject {
    func open(_ url: URL, activate: Bool)
}

/// Shows macOS user notifications.
@MainActor
public protocol NotificationPresenting: AnyObject {
    /// Asked right after the first successful login, never at app launch.
    func requestAuthorization()
    func present(_ content: SystemNotificationContent)
}

/// Presenter that does nothing. Used when the app runs without a bundle (`swift run`).
@MainActor
public final class NoopNotificationPresenter: NotificationPresenting {
    public init() {}
    public func requestAuthorization() {}
    public func present(_ content: SystemNotificationContent) {}
}
