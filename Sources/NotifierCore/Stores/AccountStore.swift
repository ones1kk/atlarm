import Foundation
import Observation

public enum AccountStoreError: Error, Equatable, Sendable {
    case emptyUsernameOrToken
    /// The site host name is empty or not a host name.
    case invalidSiteHostname
    /// `RetrieveCloudIDsForHostnames` returned no cloudId for the site host name.
    case unresolvedSiteHostname
    /// The same username (trimmed, case-insensitive) is already signed in.
    case duplicateAccount
    /// `Me` succeeded but returned no accountId.
    case missingAccountID
    /// No token stored for the account.
    case missingToken
    case api(APIError)
    /// The token store failed (Keychain OSStatus or similar).
    case tokenStore(String)
}

/// Signed-in accounts (plan 2.16, 6.4). Tokens go to `TokenStore`; the rest to `accounts.v1`.
///
/// Every account is tied to at least one Atlassian site, because some tenants return
/// notifications only for calls routed with `collabContextRoutingAri` (Phase 0 G3).
@MainActor
@Observable
public final class AccountStore {
    public static let storageKey = "accounts.v1"

    public private(set) var accounts: [Account] = []

    @ObservationIgnored private let client: any AtlassianClientProtocol
    @ObservationIgnored private let tokenStore: any TokenStore
    @ObservationIgnored private let storage: any KeyValueStoring

    public init(client: any AtlassianClientProtocol, tokenStore: any TokenStore, storage: any KeyValueStoring) {
        self.client = client
        self.tokenStore = tokenStore
        self.storage = storage
        self.accounts = Self.load(from: storage)
    }

    /// Validates the token with `Me`, resolves the site's cloudId, then stores the account and its token.
    @discardableResult
    public func login(username rawUsername: String, token rawToken: String, siteHostname rawHostname: String) async throws -> Account {
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !token.isEmpty else { throw AccountStoreError.emptyUsernameOrToken }
        guard let hostname = HostnameHint.normalize(rawHostname) else { throw AccountStoreError.invalidSiteHostname }
        let key = Account.key(for: username)
        guard !accounts.contains(where: { $0.key == key }) else { throw AccountStoreError.duplicateAccount }

        let credentials = Credentials(username: username, token: token)
        let user = try await validate(credentials)
        let site = try await resolve(hostname, credentials: credentials)
        // Re-check after the await: another login for the same user may have finished meanwhile.
        guard !accounts.contains(where: { $0.key == key }) else { throw AccountStoreError.duplicateAccount }

        do {
            try tokenStore.setToken(token, for: key)
        } catch {
            throw AccountStoreError.tokenStore(String(describing: error))
        }
        let account = Account(
            id: user.accountId,
            username: username,
            name: user.name,
            avatarURL: user.picture.flatMap(URL.init(string:)),
            hostnameHints: [site])
        accounts.append(account)
        save()
        return account
    }

    /// Validates a new token for an existing account and replaces the stored one.
    public func replaceToken(_ rawToken: String, for account: Account) async throws {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AccountStoreError.emptyUsernameOrToken }
        let user = try await validate(Credentials(username: account.username, token: token))
        do {
            try tokenStore.setToken(token, for: account.key)
        } catch {
            throw AccountStoreError.tokenStore(String(describing: error))
        }
        update(account.key) {
            $0.id = user.accountId
            $0.name = user.name
            $0.avatarURL = user.picture.flatMap(URL.init(string:))
        }
    }

    /// Re-reads name and avatar with `Me`.
    public func refreshProfile(_ account: Account) async throws {
        let user = try await validate(try credentials(for: account))
        update(account.key) {
            $0.name = user.name
            $0.avatarURL = user.picture.flatMap(URL.init(string:))
        }
    }

    public func remove(_ account: Account) {
        try? tokenStore.deleteToken(for: account.key)
        accounts.removeAll { $0.key == account.key }
        save()
    }

    /// Removes every account and every stored token.
    public func removeAll() {
        try? tokenStore.deleteAll()
        accounts = []
        storage.removeObject(forKey: Self.storageKey)
    }

    public func credentials(for account: Account) throws -> Credentials {
        let token: String?
        do {
            token = try tokenStore.token(for: account.key)
        } catch {
            throw AccountStoreError.tokenStore(String(describing: error))
        }
        guard let token else { throw AccountStoreError.missingToken }
        return Credentials(username: account.username, token: token)
    }

    // MARK: - Private

    private func validate(_ credentials: Credentials) async throws -> MeUser {
        let user: MeUser
        do {
            user = try await client.me(credentials)
        } catch let error as APIError {
            if case .decoding = error { throw AccountStoreError.missingAccountID }
            throw AccountStoreError.api(error)
        }
        guard !user.accountId.isEmpty else { throw AccountStoreError.missingAccountID }
        return user
    }

    /// Host name → cloudId with `RetrieveCloudIDsForHostnames`. A host name that does not
    /// resolve is rejected instead of being stored without a cloudId.
    private func resolve(_ hostname: String, credentials: Credentials) async throws -> HostnameHint {
        let cloudIDs: [String: String]
        do {
            cloudIDs = try await client.cloudIDs(credentials, hostnames: [hostname])
        } catch let error as APIError {
            throw AccountStoreError.api(error)
        }
        guard let cloudID = cloudIDs[hostname], !cloudID.isEmpty else {
            throw AccountStoreError.unresolvedSiteHostname
        }
        return HostnameHint(hostname: hostname, cloudID: cloudID)
    }

    private func update(_ key: String, _ change: (inout Account) -> Void) {
        guard let index = accounts.firstIndex(where: { $0.key == key }) else { return }
        change(&accounts[index])
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        storage.set(data, forKey: Self.storageKey)
    }

    private static func load(from storage: any KeyValueStoring) -> [Account] {
        guard let data = storage.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }
}
