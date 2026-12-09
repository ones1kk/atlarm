import Foundation

public enum Endpoints {
    public static let graphQL = URL(string: "https://home.atlassian.com/gateway/api/graphql")!

    /// `GET https://api.atlassian.com/ex/jira/{cloudId}/rest/api/3/project/{projectKey}`
    public static func jiraProject(cloudID: String, projectKey: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.atlassian.com"
        // Setting `path` percent-encodes characters that are not allowed in a path.
        components.path = "/ex/jira/\(cloudID)/rest/api/3/project/\(projectKey)"
        return components.url!
    }

    /// Value of the `collabContextRoutingAri` variable for a site.
    public static func collabContextRoutingAri(cloudID: String) -> String {
        "ari:cloud:platform::site/\(cloudID)"
    }
}
