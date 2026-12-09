import Foundation

/// An Atlassian site of the account (`your-site.atlassian.net`) and its cloudId.
/// Notification calls are always routed to a site with `collabContextRoutingAri`.
public struct HostnameHint: Sendable, Codable, Equatable, Hashable {
    public var hostname: String
    public var cloudID: String?

    public init(hostname: String, cloudID: String? = nil) {
        self.hostname = hostname
        self.cloudID = cloudID
    }

    /// Lower-cased host name from user input. Accepts a pasted URL such as
    /// `https://Your-Site.atlassian.net/jira` and keeps only the host. Nil when nothing usable is left.
    public static func normalize(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = text.range(of: "://") {
            text = String(text[scheme.upperBound...])
        }
        if let end = text.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            text = String(text[..<end])
        }
        while text.hasSuffix(".") { text.removeLast() }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard text.contains("."), !text.hasPrefix("."),
              text.unicodeScalars.allSatisfy(allowed.contains)
        else { return nil }
        return text
    }
}

/// A signed-in Atlassian account. The token lives in the `TokenStore`, never here.
public struct Account: Sendable, Codable, Equatable, Identifiable {
    /// Atlassian accountId returned by `Me`. Used for API calls and links.
    public var id: String
    /// Account e-mail.
    public var username: String
    public var name: String?
    public var avatarURL: URL?
    public var hostnameHints: [HostnameHint]

    public init(id: String, username: String, name: String? = nil, avatarURL: URL? = nil, hostnameHints: [HostnameHint] = []) {
        self.id = id
        self.username = username
        self.name = name
        self.avatarURL = avatarURL
        self.hostnameHints = hostnameHints
    }

    /// Key for storage and the Keychain: the trimmed, lower-cased username.
    public var key: String { Account.key(for: username) }

    public static func key(for username: String) -> String {
        username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Cloud IDs of sites that resolved, in hint order. Empty means notifications cannot be
    /// fetched: the account has to sign in again with its site host name.
    public var cloudIDs: [String] { hostnameHints.compactMap(\.cloudID) }

    public var profileURL: URL? { URL(string: "https://home.atlassian.com/people/\(id)") }
}
