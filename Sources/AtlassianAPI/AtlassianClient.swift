import Foundation

public protocol AtlassianClientProtocol: Sendable {
    func me(_ c: Credentials) async throws -> MeUser
    func myNotifications(
        _ c: Credentials, after: String?, flat: Bool,
        readState: ReadState?, cloudID: String?
    ) async throws -> NotificationFeedPage
    func notificationIDs(
        _ c: Credentials, groupID: String, groupSize: Int,
        readState: ReadState?, cloudID: String?
    ) async throws -> [String]
    func markAsRead(_ c: Credentials, ids: [String], cloudID: String?) async throws
    func markAsUnread(_ c: Credentials, ids: [String], cloudID: String?) async throws
    /// Lower-cased hostname → cloudId. Hostnames that do not resolve are absent.
    func cloudIDs(_ c: Credentials, hostnames: [String]) async throws -> [String: String]
    /// `projectTypeKey` of a Jira project, e.g. `software`, `service_desk`, `product_discovery`.
    func jiraProjectType(_ c: Credentials, cloudID: String, projectKey: String) async throws -> String
}

/// `URLSession` implementation of `AtlassianClientProtocol`.
///
/// The token and the `Authorization` header must never be logged.
public final class AtlassianClient: AtlassianClientProtocol {
    /// The API enforces this page size as its upper bound.
    public static let pageSize = 100

    private let session: URLSession
    private let now: @Sendable () -> Date

    public init(session: URLSession = AtlassianClient.makeSession(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.now = now
    }

    public static func makeConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.waitsForConnectivity = false
        return config
    }

    public static func makeSession() -> URLSession {
        URLSession(configuration: makeConfiguration())
    }

    // MARK: - Operations

    public func me(_ c: Credentials) async throws -> MeUser {
        let data: MeData = try await graphQL(c, query: GraphQLDocuments.me, variables: [:])
        // A 200 without an accountId (for example only `errors`, or a null user) is not a valid login.
        guard let user = data.me?.user, let accountId = user.accountId, !accountId.isEmpty else {
            throw APIError.decoding("me.user.accountId is missing")
        }
        return MeUser(accountId: accountId, name: user.name, picture: user.picture)
    }

    public func myNotifications(
        _ c: Credentials, after: String?, flat: Bool,
        readState: ReadState?, cloudID: String?
    ) async throws -> NotificationFeedPage {
        var variables: [String: Any] = [
            "first": Self.pageSize,
            "flat": flat,
            "readState": readState?.rawValue ?? NSNull(),
        ]
        if let after { variables["after"] = after }
        addRouting(&variables, cloudID: cloudID)

        let data: MyNotificationsData = try await graphQL(c, query: GraphQLDocuments.myNotifications, variables: variables)
        guard let notifications = data.notifications else { return .empty }
        let feed = notifications.notificationFeed
        return NotificationFeedPage(
            unseenNotificationCount: notifications.unseenNotificationCount ?? 0,
            hasNextPage: feed?.pageInfo?.hasNextPage ?? false,
            endCursor: feed?.pageInfo?.endCursor,
            nodes: feed?.nodes ?? []
        )
    }

    public func notificationIDs(
        _ c: Credentials, groupID: String, groupSize: Int,
        readState: ReadState?, cloudID: String?
    ) async throws -> [String] {
        var variables: [String: Any] = [
            "groupId": groupID,
            "first": groupSize,
            "readState": readState?.rawValue ?? NSNull(),
        ]
        addRouting(&variables, cloudID: cloudID)
        let data: GroupData = try await graphQL(c, query: GraphQLDocuments.notificationsByGroupId, variables: variables)
        return data.notifications?.notificationGroup?.nodes?.map(\.notificationId) ?? []
    }

    public func markAsRead(_ c: Credentials, ids: [String], cloudID: String?) async throws {
        try await mark(c, document: GraphQLDocuments.markAsRead, ids: ids, cloudID: cloudID)
    }

    public func markAsUnread(_ c: Credentials, ids: [String], cloudID: String?) async throws {
        try await mark(c, document: GraphQLDocuments.markAsUnread, ids: ids, cloudID: cloudID)
    }

    public func cloudIDs(_ c: Credentials, hostnames: [String]) async throws -> [String: String] {
        let data: TenantContextsData = try await graphQL(
            c, query: GraphQLDocuments.cloudIDsForHostnames, variables: ["hostNames": hostnames])
        var result: [String: String] = [:]
        for context in data.tenantContexts ?? [] {
            guard let context, let host = context.hostName, let cloudId = context.cloudId else { continue }
            result[host.lowercased()] = cloudId
        }
        return result
    }

    public func jiraProjectType(_ c: Credentials, cloudID: String, projectKey: String) async throws -> String {
        var request = URLRequest(url: Endpoints.jiraProject(cloudID: cloudID, projectKey: projectKey))
        request.httpMethod = "GET"
        applyHeaders(&request, c)
        let body = try await send(request)
        do {
            let dto = try JSONDecoder().decode(JiraProjectDTO.self, from: body)
            guard let key = dto.projectTypeKey else { throw APIError.decoding("projectTypeKey is missing") }
            return key
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    // MARK: - Transport

    private func mark(_ c: Credentials, document: String, ids: [String], cloudID: String?) async throws {
        var variables: [String: Any] = ["notificationIDs": ids]
        addRouting(&variables, cloudID: cloudID)
        // The mutation result is not used: HTTP 200 without `errors` means success.
        let _: IgnoredData = try await graphQL(c, query: document, variables: variables)
    }

    /// The key is omitted entirely when there is no cloudId.
    private func addRouting(_ variables: inout [String: Any], cloudID: String?) {
        if let cloudID {
            variables["collabContextRoutingAri"] = Endpoints.collabContextRoutingAri(cloudID: cloudID)
        }
    }

    private func applyHeaders(_ request: inout URLRequest, _ c: Credentials) {
        request.setValue(c.basicAuthorizationHeader, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
    }

    private func graphQL<T: Decodable>(_ c: Credentials, query: String, variables: [String: Any]) async throws -> T {
        var request = URLRequest(url: Endpoints.graphQL)
        request.httpMethod = "POST"
        applyHeaders(&request, c)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])

        let body = try await send(request)
        let decoder = JSONDecoder()

        if let envelope = try? decoder.decode(ErrorsEnvelope.self, from: body),
           let errors = envelope.errors, !errors.isEmpty {
            throw APIError.graphQL(messages: errors.map { $0.message ?? "" })
        }
        do {
            let envelope = try decoder.decode(DataEnvelope<T>.self, from: body)
            guard let data = envelope.data else { throw APIError.decoding("data is null") }
            return data
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    /// Sends the request and maps HTTP statuses to `APIError`. Returns the body for 2xx.
    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError.transport(error.code)
        } catch is CancellationError {
            throw APIError.transport(.cancelled)
        } catch {
            throw APIError.transport(.unknown)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.transport(.badServerResponse) }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401, 403, 404:
            throw APIError.unauthorized(status: http.statusCode)
        case 429:
            throw APIError.rateLimited(retryAt: RetryAfter.parse(http.value(forHTTPHeaderField: "Retry-After"), now: now()))
        default:
            throw APIError.server(status: http.statusCode)
        }
    }
}

/// Decodes any JSON value and discards it.
private struct IgnoredData: Decodable {
    init(from decoder: Decoder) throws {}
}
