import Foundation

/// Finds notifications that appeared since the previous fetch of the same account (plan 2.11).
///
/// Unlike Atlassify, the first successful fetch of each account only records a baseline and
/// reports nothing (plan 3.2), so launching the app does not raise "You have N notifications".
/// Compare unfiltered data; apply filters to the result.
public struct NewNotificationDetector: Sendable {
    private var known: [String: Set<String>] = [:]

    public init() {}

    public mutating func detect(accountKey: String, notifications: [AppNotification]) -> [AppNotification] {
        let ids = Set(notifications.map(\.id))
        defer { known[accountKey] = ids }
        guard let previous = known[accountKey] else { return [] }
        return notifications.filter { !previous.contains($0.id) }
    }

    public mutating func forget(accountKey: String) {
        known[accountKey] = nil
    }

    public func hasBaseline(for accountKey: String) -> Bool {
        known[accountKey] != nil
    }
}
