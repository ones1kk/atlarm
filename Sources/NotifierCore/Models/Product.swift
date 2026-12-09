import Foundation

/// Products a notification can belong to (plan 2.6). Raw values match Atlassify's type strings.
public enum Product: String, Sendable, Codable, CaseIterable, Comparable {
    case atlassian
    case bitbucket
    case compass
    case confluence
    case home
    case jira
    case jiraProductDiscovery = "jira_product_discovery"
    case jiraServiceManagement = "jira_service_management"
    case rovo
    case rovoDev = "rovo_dev"
    case teams

    public var displayName: String {
        switch self {
        case .atlassian: "Atlassian"
        case .bitbucket: "Bitbucket"
        case .compass: "Compass"
        case .confluence: "Confluence"
        case .home: "Home"
        case .jira: "Jira"
        case .jiraProductDiscovery: "Jira Product Discovery"
        case .jiraServiceManagement: "Jira Service Management"
        case .rovo: "Rovo Chat"
        case .rovoDev: "Rovo Dev"
        case .teams: "Teams"
        }
    }

    /// Only Bitbucket has a product home link.
    public var homeURL: URL? {
        self == .bitbucket ? URL(string: "https://bitbucket.org") : nil
    }

    /// Alphabetical grouping sorts by the type string, not the display name.
    public static func < (lhs: Product, rhs: Product) -> Bool { lhs.rawValue < rhs.rawValue }
}
