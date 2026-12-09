import NotifierCore

/// SF Symbols used instead of product logos (no Atlassian marks in this repository).
extension Product {
    var symbolName: String {
        switch self {
        case .atlassian: "bell"
        case .bitbucket: "chevron.left.forwardslash.chevron.right"
        case .compass: "safari"
        case .confluence: "doc.text"
        case .home: "house"
        case .jira: "checklist"
        case .jiraProductDiscovery: "lightbulb"
        case .jiraServiceManagement: "lifepreserver"
        case .rovo: "sparkles"
        case .rovoDev: "hammer"
        case .teams: "person.3"
        }
    }
}
