import Foundation

public enum APIError: Error, Equatable, Sendable {
    /// HTTP 401, 403 or 404. The user has to fix the token.
    case unauthorized(status: Int)
    /// HTTP 429. `retryAt` comes from `Retry-After`, nil when absent or unparseable.
    case rateLimited(retryAt: Date?)
    /// HTTP 5xx and other unexpected statuses. Not retried before the next poll.
    case server(status: Int)
    /// HTTP 2xx with a non-empty GraphQL `errors` array.
    case graphQL(messages: [String])
    /// The request never produced an HTTP response.
    case transport(URLError.Code)
    /// The body could not be decoded, or a required value was missing.
    case decoding(String)
}
