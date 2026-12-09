import Foundation

/// What the menu bar item needs to know (plan 2.12).
public struct StatusSnapshot: Sendable, Equatable {
    public var count: Int
    public var hasMore: Bool
    public var hasAnyError: Bool
    public var isOnline: Bool

    public init(count: Int, hasMore: Bool, hasAnyError: Bool, isOnline: Bool) {
        self.count = count
        self.hasMore = hasMore
        self.hasAnyError = hasAnyError
        self.isOnline = isOnline
    }
}

public enum StatusIcon: Sendable, Equatable {
    case idle
    case active
    case offline
    case error
}

public enum StatusPresentation {
    /// `"{count}"` plus `+` when more exist; empty unless online, error-free, non-zero and enabled.
    public static func title(_ s: StatusSnapshot, showCount: Bool) -> String {
        guard s.isOnline, !s.hasAnyError, s.count > 0, showCount else { return "" }
        return "\(s.count)" + (s.hasMore ? "+" : "")
    }

    /// Error wins over offline, which wins over active; otherwise idle.
    public static func icon(_ s: StatusSnapshot, useUnreadActiveIcon: Bool) -> StatusIcon {
        if s.hasAnyError { return .error }
        if !s.isOnline { return .offline }
        if s.count > 0 && useUnreadActiveIcon { return .active }
        return .idle
    }
}
