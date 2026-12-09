import Foundation
import Testing
@testable import AtlassianAPI

@Suite("Request shape")
struct RequestTests {
    @Test("GraphQL requests use the documented URL, method and headers")
    func headers() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("me")) }
        _ = try await stub.client.me(credentials)

        let request = try #require(stub.log.requests.first)
        #expect(request.url == URL(string: "https://home.atlassian.com/gateway/api/graphql"))
        #expect(request.httpMethod == "POST")
        let expectedAuth = "Basic " + Data("user@example.com:test-token".utf8).base64EncodedString()
        #expect(request.value(forHTTPHeaderField: "Authorization") == expectedAuth)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-cache")
    }

    @Test("Me sends the Me document")
    func meBody() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("me")) }
        _ = try await stub.client.me(credentials)
        let body = try stub.log.requests[0].jsonBody()
        #expect(body["query"] as? String == GraphQLDocuments.me)
    }

    @Test("MyNotifications without cloudID omits collabContextRoutingAri and sends null readState")
    func myNotificationsUnscoped() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("my-notifications-empty")) }
        _ = try await stub.client.myNotifications(credentials, after: nil, flat: false, readState: nil, cloudID: nil)

        let body = try stub.log.requests[0].jsonBody()
        #expect(body["query"] as? String == GraphQLDocuments.myNotifications)
        let variables = try #require(body["variables"] as? [String: Any])
        #expect(variables["first"] as? Int == 100)
        #expect(variables["flat"] as? Bool == false)
        #expect(variables["readState"] is NSNull)
        #expect(variables.keys.contains("collabContextRoutingAri") == false)
        #expect(variables.keys.contains("after") == false)
    }

    @Test("MyNotifications with cloudID and cursor")
    func myNotificationsScoped() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("my-notifications-empty")) }
        _ = try await stub.client.myNotifications(
            credentials, after: "cursor-1", flat: true, readState: .unread, cloudID: "cloud-1")

        let variables = try #require(try stub.log.requests[0].jsonBody()["variables"] as? [String: Any])
        #expect(variables["collabContextRoutingAri"] as? String == "ari:cloud:platform::site/cloud-1")
        #expect(variables["after"] as? String == "cursor-1")
        #expect(variables["readState"] as? String == "unread")
        #expect(variables["flat"] as? Bool == true)
    }

    @Test("RetrieveNotificationsByGroupId variables")
    func groupVariables() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("group")) }
        _ = try await stub.client.notificationIDs(
            credentials, groupID: "group-0001", groupSize: 3, readState: .unread, cloudID: nil)

        let body = try stub.log.requests[0].jsonBody()
        #expect(body["query"] as? String == GraphQLDocuments.notificationsByGroupId)
        let variables = try #require(body["variables"] as? [String: Any])
        #expect(variables["groupId"] as? String == "group-0001")
        #expect(variables["first"] as? Int == 3)
        #expect(variables["readState"] as? String == "unread")
        #expect(variables.keys.contains("collabContextRoutingAri") == false)
    }

    @Test("MarkAsRead and MarkAsUnread use notificationIDs")
    func markVariables() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("mark-as-read")) }
        try await stub.client.markAsRead(credentials, ids: ["a", "b"], cloudID: "cloud-1")
        try await stub.client.markAsUnread(credentials, ids: ["c"], cloudID: nil)

        let read = try stub.log.requests[0].jsonBody()
        #expect(read["query"] as? String == GraphQLDocuments.markAsRead)
        let readVars = try #require(read["variables"] as? [String: Any])
        #expect(readVars["notificationIDs"] as? [String] == ["a", "b"])
        #expect(readVars["collabContextRoutingAri"] as? String == "ari:cloud:platform::site/cloud-1")

        let unread = try stub.log.requests[1].jsonBody()
        #expect(unread["query"] as? String == GraphQLDocuments.markAsUnread)
        let unreadVars = try #require(unread["variables"] as? [String: Any])
        #expect(unreadVars["notificationIDs"] as? [String] == ["c"])
        #expect(unreadVars.keys.contains("collabContextRoutingAri") == false)
    }

    @Test("RetrieveCloudIDsForHostnames variables")
    func cloudIDVariables() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("cloud-ids")) }
        _ = try await stub.client.cloudIDs(credentials, hostnames: ["example.atlassian.net"])
        let body = try stub.log.requests[0].jsonBody()
        #expect(body["query"] as? String == GraphQLDocuments.cloudIDsForHostnames)
        let variables = try #require(body["variables"] as? [String: Any])
        #expect(variables["hostNames"] as? [String] == ["example.atlassian.net"])
    }

    @Test("Jira project uses GET on the REST URL with the same headers")
    func jiraProject() async throws {
        let stub = makeStubbedClient { try respond($0, body: fixture("jira-project")) }
        _ = try await stub.client.jiraProjectType(credentials, cloudID: "cloud-1", projectKey: "PROJ")
        let request = try #require(stub.log.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://api.atlassian.com/ex/jira/cloud-1/rest/api/3/project/PROJ")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-cache")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Basic ") == true)
    }

    @Test("Credentials description hides the token")
    func redaction() {
        #expect(!String(describing: credentials).contains("test-token"))
    }
}
