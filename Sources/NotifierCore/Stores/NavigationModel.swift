import Foundation
import Observation

/// Current screen inside the popover and the focused notification.
@MainActor
@Observable
public final class NavigationModel {
    public enum Route: Sendable, Equatable {
        case notifications
        case about
    }

    public var route: Route = .notifications
    public var focusedNotificationID: String?

    public init() {}

    /// Called when the popover closes.
    public func reset() {
        route = .notifications
        focusedNotificationID = nil
    }
}
