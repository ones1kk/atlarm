import Foundation

/// Looks up a Jira project's `projectTypeKey` (plan 2.6). Injected so Phase 1 can run without it.
public protocol JiraProjectTypeResolving: Sendable {
    /// Returns nil on any failure; the caller then falls back to `jira`.
    func projectTypeKey(siteHostname: String, projectKey: String) async -> String?
}

/// Infers the product of a notification from its analytics attributes (plan 2.6).
public struct ProductInference: Sendable {
    /// Result of the synchronous rule table.
    public enum Rule: Sendable, Equatable {
        case product(Product)
        /// `registrationProduct` is jira with an unknown `subProduct`: the project type decides.
        case needsJiraProjectType
    }

    public let jiraResolver: (any JiraProjectTypeResolving)?

    public init(jiraResolver: (any JiraProjectTypeResolving)? = nil) {
        self.jiraResolver = jiraResolver
    }

    public func infer(_ item: NotificationItemDTO) async -> Product {
        let attributes = item.analyticsAttributes ?? []
        let rule = Self.rule(
            registrationProduct: Self.attribute("registrationProduct", in: attributes),
            subProduct: Self.attribute("subProduct", in: attributes),
            message: item.content.message)

        switch rule {
        case .product(let product):
            return product
        case .needsJiraProjectType:
            return await jiraProduct(path: item.content.path ?? [])
        }
    }

    public static func rule(registrationProduct: String?, subProduct: String?, message: String) -> Rule {
        switch registrationProduct?.lowercased() {
        case "bitbucket": return .product(.bitbucket)
        case "compass": return .product(.compass)
        case "confluence": return .product(.confluence)
        case "jira":
            switch subProduct?.lowercased() {
            case "core", "software": return .product(.jira)
            case "servicedesk": return .product(.jiraServiceManagement)
            default: return .needsJiraProjectType
            }
        case "opsgenie": return .product(.jiraServiceManagement)
        case "people-and-teams-collective": return .product(.teams)
        case "post-office":
            if message == "Rovo Dev session is waiting for your input" || message.contains("AI generated code") {
                return .product(.rovoDev)
            }
            if message.hasPrefix("Rovo Dev has created a pull request") {
                return .product(.bitbucket)
            }
            return .product(.atlassian)
        case "rovo": return .product(.rovo)
        case "team-central": return .product(.home)
        default: return .product(.atlassian)
        }
    }

    /// Maps a Jira `projectTypeKey` to a product. Unknown keys and failures are plain Jira.
    public static func product(forJiraProjectType key: String?) -> Product {
        switch key {
        case "product_discovery": .jiraProductDiscovery
        case "service_desk": .jiraServiceManagement
        default: .jira
        }
    }

    private func jiraProduct(path: [LinkedObjectDTO]) async -> Product {
        guard let first = path.first else { return .jira }
        guard let jiraResolver,
              let host = first.url.flatMap(URL.init(string:))?.host(),
              let projectKey = first.title?.split(separator: "-", omittingEmptySubsequences: false).first,
              !projectKey.isEmpty
        else { return .jira }
        let key = await jiraResolver.projectTypeKey(siteHostname: host, projectKey: String(projectKey))
        return Self.product(forJiraProjectType: key)
    }

    private static func attribute(_ key: String, in attributes: [AnalyticsAttributeDTO]) -> String? {
        attributes.first { $0.key == key }?.value
    }
}
