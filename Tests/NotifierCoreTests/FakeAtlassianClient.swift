import Foundation
@testable import NotifierCore

/// In-memory `AtlassianClientProtocol` that records calls and returns canned responses.
final class FakeAtlassianClient: AtlassianClientProtocol, @unchecked Sendable {
    enum Call: Equatable {
        case me
        case myNotifications(after: String?, flat: Bool, readState: ReadState?, cloudID: String?)
        case notificationIDs(groupID: String, groupSize: Int, readState: ReadState?, cloudID: String?)
        case markAsRead(ids: [String], cloudID: String?)
        case markAsUnread(ids: [String], cloudID: String?)
        case cloudIDs([String])
        case jiraProjectType(cloudID: String, projectKey: String)
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    var calls: [Call] { lock.withLock { _calls } }

    var meResult: Result<MeUser, APIError> = .success(MeUser(accountId: "account-1", name: "User A"))
    /// Pages keyed by "cloudID|after" ("-" for nil).
    var pages: [String: Result<NotificationFeedPage, APIError>] = [:]
    var groupIDs: [String: Result<[String], APIError>] = [:]
    var markError: APIError?
    /// cloudIDs for which mark mutations fail.
    var failingMarkScopes: Set<String> = []
    var cloudIDMap: [String: String] = [testSiteHostname: testCloudID]
    var cloudIDsError: APIError?
    /// Suspends myNotifications until resumed, to test races.
    var notificationsGate: (@Sendable () async -> Void)?

    private func record(_ call: Call) { lock.withLock { _calls.append(call) } }

    static func key(_ cloudID: String?, _ after: String?) -> String { "\(cloudID ?? "-")|\(after ?? "-")" }

    func setPages(_ pages: [NotificationFeedPage], cloudID: String? = testCloudID) {
        var after: String? = nil
        for page in pages {
            self.pages[Self.key(cloudID, after)] = .success(page)
            after = page.endCursor
        }
    }

    func me(_ c: Credentials) async throws -> MeUser {
        record(.me)
        return try meResult.get()
    }

    func myNotifications(_ c: Credentials, after: String?, flat: Bool, readState: ReadState?, cloudID: String?) async throws -> NotificationFeedPage {
        record(.myNotifications(after: after, flat: flat, readState: readState, cloudID: cloudID))
        if let gate = notificationsGate { await gate() }
        guard let result = pages[Self.key(cloudID, after)] else { return .empty }
        return try result.get()
    }

    func notificationIDs(_ c: Credentials, groupID: String, groupSize: Int, readState: ReadState?, cloudID: String?) async throws -> [String] {
        record(.notificationIDs(groupID: groupID, groupSize: groupSize, readState: readState, cloudID: cloudID))
        return try (groupIDs[groupID] ?? .success([])).get()
    }

    func markAsRead(_ c: Credentials, ids: [String], cloudID: String?) async throws {
        record(.markAsRead(ids: ids, cloudID: cloudID))
        try failIfNeeded(cloudID)
    }

    func markAsUnread(_ c: Credentials, ids: [String], cloudID: String?) async throws {
        record(.markAsUnread(ids: ids, cloudID: cloudID))
        try failIfNeeded(cloudID)
    }

    private func failIfNeeded(_ cloudID: String?) throws {
        if let markError { throw markError }
        if failingMarkScopes.contains(cloudID ?? "-") { throw APIError.server(status: 500) }
    }

    func cloudIDs(_ c: Credentials, hostnames: [String]) async throws -> [String: String] {
        record(.cloudIDs(hostnames))
        if let cloudIDsError { throw cloudIDsError }
        return cloudIDMap.filter { hostnames.contains($0.key) }
    }

    func jiraProjectType(_ c: Credentials, cloudID: String, projectKey: String) async throws -> String {
        record(.jiraProjectType(cloudID: cloudID, projectKey: projectKey))
        return "software"
    }
}
