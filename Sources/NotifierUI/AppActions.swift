import Foundation

/// App-level actions the screens can trigger. Wired by the executable target.
@MainActor
public struct AppActions {
    public var refresh: @MainActor () -> Void
    public var didLogin: @MainActor () -> Void
    public var quit: @MainActor () -> Void

    public init(
        refresh: @escaping @MainActor () -> Void,
        didLogin: @escaping @MainActor () -> Void,
        quit: @escaping @MainActor () -> Void
    ) {
        self.refresh = refresh
        self.didLogin = didLogin
        self.quit = quit
    }
}

/// Version strings from the app bundle (written by scripts/bundle.sh).
public enum AppInfo {
    public static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Atlarm"
    }

    /// `CFBundleShortVersionString`, or `0.0.0-dev` when running without a bundle.
    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0-dev"
    }

    public static var build: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    public static let repositoryURL = URL(string: "https://github.com/ones1kk/atlarm")!
}

enum Links {
    static let createToken = URL(string: "https://id.atlassian.com/manage-profile/security/api-tokens")!
    static let tokenHelp = URL(string: "https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/#Create-an-API-token-with-scopes")!
}
