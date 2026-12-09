import Foundation

/// Per-product display rules (plan 2.7, Atlassify `products/strategies/*`).
public enum ProductDisplayRules {
    /// Main line under the message.
    public static func bodyLine(_ n: AppNotification) -> String {
        switch n.product {
        case .rovoDev:
            // "{message} for {last segment of the URL path}"
            let context = n.url.flatMap(URL.init(string:))?.path.split(separator: "/", omittingEmptySubsequences: false).last
            return "\(n.message) for \(context.map(String.init) ?? "")"
        default:
            return n.entity?.title ?? ""
        }
    }

    /// Footer line next to the product symbol.
    public static func footerLine(_ n: AppNotification) -> String {
        switch n.product {
        case .bitbucket:
            // Workspace/repository: pieces 4 and 5 of the entity URL split by "/".
            guard let url = n.entity?.url else { return "" }
            return url.split(separator: "/", omittingEmptySubsequences: false)
                .dropFirst(3).prefix(2).joined(separator: "/")
        case .home:
            if let key = goalOrProjectKey(n.path?.url) {
                // Same as Atlassify: only the first occurrence of each string is removed.
                return removingFirst("Goals", from: removingFirst("Atlassian Home", from: key + (n.path?.title ?? "")))
            }
            return defaultFooter(n)
        default:
            return defaultFooter(n)
        }
    }

    public static func avatarShape(_ n: AppNotification) -> AvatarShape {
        if n.product == .compass, isCompassScorecard(n) { return .square }
        return .circle
    }

    /// Actor kind used by the actor filter (plan 2.7, `filters/actor.ts`).
    public static func actorKind(_ n: AppNotification) -> ActorKind {
        guard let name = n.actor.displayName, !name.isEmpty else { return .automation }
        if name.hasPrefix("Automation for") { return .automation }
        switch n.product {
        case .rovo, .rovoDev:
            return .rovo
        case .bitbucket:
            if name == "Rovo Dev" || n.message == "Rovo Dev has created a pull request" { return .rovo }
            return .user
        case .compass:
            return isCompassScorecard(n) ? .automation : .user
        default:
            return .user
        }
    }

    /// Native notification body: footer plus ": {entity.title}" when present (plan 2.11).
    public static func systemNotificationBody(_ n: AppNotification) -> String {
        var footer = footerLine(n)
        if let title = n.entity?.title, !title.isEmpty {
            footer += ": \(title)"
        }
        return footer
    }

    // MARK: - Helpers

    private static func defaultFooter(_ n: AppNotification) -> String {
        if let path = n.path { return path.title ?? "" }
        return n.product.displayName
    }

    private static func isCompassScorecard(_ n: AppNotification) -> Bool {
        n.message.contains("a scorecard")
    }

    /// Key from a path URL like `/goal/{key}/about` or `/project/{key}/about`.
    static func goalOrProjectKey(_ url: String?) -> String? {
        guard let url else { return nil }
        let regex = /\/(goal|project)\/([^\/]+)\/about/
        return (try? regex.firstMatch(in: url)).flatMap { $0 }.map { String($0.output.2) }
    }

    private static func removingFirst(_ target: String, from text: String) -> String {
        guard let range = text.range(of: target) else { return text }
        var copy = text
        copy.removeSubrange(range)
        return copy
    }
}
