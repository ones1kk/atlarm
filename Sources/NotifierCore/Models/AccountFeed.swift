import Foundation

/// Per-account fetch failure (plan 2.13, with 401/403/404 → badCredentials per 3.2).
public enum FeedError: Error, Sendable, Equatable {
    case badCredentials
    /// The account has no resolved site. It has to sign in again with its site host name.
    case missingSite
    case badRequest
    case network
    case offline
    case rateLimited(until: Date?)
    case unknown

    public init(_ error: Error) {
        switch error {
        case let api as APIError: self.init(api)
        case AccountFeedFetcherError.noResolvedSite: self = .missingSite
        case is CancellationError: self = .network
        default: self = .unknown
        }
    }

    public init(_ error: APIError) {
        switch error {
        case .unauthorized: self = .badCredentials
        case .graphQL: self = .badRequest
        case .rateLimited(let until): self = .rateLimited(until: until)
        case .transport(let code):
            switch code {
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
                self = .offline
            default:
                self = .network
            }
        case .server, .decoding: self = .unknown
        }
    }

    /// Same error kind, ignoring the rate-limit instant. Used to decide whether all accounts
    /// share one error (shown full-screen) or not.
    public var kind: String {
        switch self {
        case .badCredentials: "badCredentials"
        case .missingSite: "missingSite"
        case .badRequest: "badRequest"
        case .network: "network"
        case .offline: "offline"
        case .rateLimited: "rateLimited"
        case .unknown: "unknown"
        }
    }
}

public struct AccountFeed: Sendable, Equatable, Identifiable {
    public var account: Account
    public var notifications: [AppNotification]
    public var hasMore: Bool
    public var error: FeedError?

    public var id: String { account.key }

    public init(account: Account, notifications: [AppNotification] = [], hasMore: Bool = false, error: FeedError? = nil) {
        self.account = account
        self.notifications = notifications
        self.hasMore = hasMore
        self.error = error
    }
}
