import Foundation

/// Atlassian account e-mail and API token used for HTTP Basic authentication.
public struct Credentials: Sendable, Equatable {
    public var username: String
    public var token: String

    public init(username: String, token: String) {
        self.username = username
        self.token = token
    }

    /// `Basic base64(username:token)`. Never log this value.
    public var basicAuthorizationHeader: String {
        "Basic " + Data("\(username):\(token)".utf8).base64EncodedString()
    }
}

extension Credentials: CustomStringConvertible, CustomDebugStringConvertible {
    // Keep the token out of logs and debugger output.
    public var description: String { "Credentials(username: \(username), token: <redacted>)" }
    public var debugDescription: String { description }
}
