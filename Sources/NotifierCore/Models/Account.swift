import Foundation

public struct HostnameHint: Sendable, Codable, Equatable, Hashable {
    public var hostname: String
    public var cloudID: String?

    public init(hostname: String, cloudID: String? = nil) {
        self.hostname = hostname
        self.cloudID = cloudID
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

    /// Cloud IDs of hints that resolved, in hint order.
    public var cloudIDs: [String] { hostnameHints.compactMap(\.cloudID) }

    public var profileURL: URL? { URL(string: "https://home.atlassian.com/people/\(id)") }
}
