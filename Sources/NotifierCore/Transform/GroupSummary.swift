import Foundation

/// Content of the group line under a grouped notification (plan 2.9).
///
/// Kept structured so the UI can localize it; `englishText` matches Atlassify's wording.
public enum GroupSummary: Sendable, Equatable {
    /// `+N update(s) from {name}` with ` and others` when there is more than one actor.
    case fromActor(count: Int, name: String, andOthers: Bool)
    /// `+N other update(s)` when the server sent no additional actors.
    case others(count: Int)

    /// nil for notifications that are not groups.
    public init?(_ group: NotificationGroup) {
        guard group.isGroup else { return nil }
        let count = group.size - 1
        if let first = group.additionalActors.first {
            self = .fromActor(count: count, name: first.displayName ?? "", andOthers: group.additionalActors.count > 1)
        } else {
            self = .others(count: count)
        }
    }

    public var englishText: String {
        switch self {
        case let .fromActor(count, name, andOthers):
            "+\(count) \(count == 1 ? "update" : "updates") from \(name)" + (andOthers ? " and others" : "")
        case let .others(count):
            "+\(count) other \(count == 1 ? "update" : "updates")"
        }
    }
}
