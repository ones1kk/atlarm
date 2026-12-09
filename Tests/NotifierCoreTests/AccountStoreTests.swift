import Foundation
import Testing
@testable import NotifierCore

@MainActor
@Suite("AccountStore")
struct AccountStoreTests {
    let client = FakeAtlassianClient()
    let tokens = InMemoryTokenStore()
    let storage = InMemoryKeyValueStore()

    func makeStore() -> AccountStore {
        AccountStore(client: client, tokenStore: tokens, storage: storage)
    }

    @Test("Login validates with Me and stores account and token")
    func login() async throws {
        client.meResult = .success(MeUser(accountId: "account-1", name: "User A", picture: "https://example.com/avatar.png"))
        let store = makeStore()
        let account = try await store.login(username: "  User@Example.com ", token: " test-token ")

        #expect(account == Account(id: "account-1", username: "User@Example.com", name: "User A", avatarURL: URL(string: "https://example.com/avatar.png")))
        #expect(store.accounts == [account])
        #expect(tokens.all == ["user@example.com": "test-token"])
        #expect(client.calls == [.me])
        #expect(storage.data(forKey: AccountStore.storageKey) != nil)
    }

    @Test("Login fails when Me has no accountId")
    func missingAccountID() async {
        client.meResult = .success(MeUser(accountId: ""))
        let store = makeStore()
        await #expect(throws: AccountStoreError.missingAccountID) {
            try await store.login(username: "user@example.com", token: "t")
        }
        #expect(store.accounts.isEmpty)
        #expect(tokens.all.isEmpty)
    }

    @Test("Login fails when the client reports a missing accountId")
    func decodingMissingAccountID() async {
        client.meResult = .failure(.decoding("me.user.accountId is missing"))
        await #expect(throws: AccountStoreError.missingAccountID) {
            try await makeStore().login(username: "user@example.com", token: "t")
        }
    }

    @Test("Login surfaces API errors")
    func apiError() async {
        client.meResult = .failure(.unauthorized(status: 401))
        await #expect(throws: AccountStoreError.api(.unauthorized(status: 401))) {
            try await makeStore().login(username: "user@example.com", token: "t")
        }
    }

    @Test("Duplicate username (trimmed, case-insensitive) is rejected before calling the API")
    func duplicate() async throws {
        let store = makeStore()
        try await store.login(username: "user@example.com", token: "t")
        await #expect(throws: AccountStoreError.duplicateAccount) {
            try await store.login(username: " USER@example.com", token: "t2")
        }
        #expect(client.calls == [.me])
    }

    @Test("Empty input is rejected")
    func empty() async {
        await #expect(throws: AccountStoreError.emptyUsernameOrToken) {
            try await makeStore().login(username: " ", token: "t")
        }
    }

    @Test("Accounts survive a restart")
    func persistence() async throws {
        let first = makeStore()
        let account = try await first.login(username: "user@example.com", token: "t")
        let second = makeStore()
        #expect(second.accounts == [account])
        #expect(try second.credentials(for: account) == Credentials(username: "user@example.com", token: "t"))
    }

    @Test("Restores JSON with unknown keys")
    func unknownKeys() {
        let json = #"[{"id":"account-1","username":"user@example.com","name":"User A","hostnameHints":[{"hostname":"example.atlassian.net","cloudID":"c1","future":1}],"futureField":true}]"#
        storage.set(Data(json.utf8), forKey: AccountStore.storageKey)
        let store = makeStore()
        #expect(store.accounts.count == 1)
        #expect(store.accounts.first?.cloudIDs == ["c1"])
    }

    @Test("Remove deletes the account and its token")
    func remove() async throws {
        let store = makeStore()
        let account = try await store.login(username: "user@example.com", token: "t")
        store.remove(account)
        #expect(store.accounts.isEmpty)
        #expect(tokens.all.isEmpty)
        #expect(makeStore().accounts.isEmpty)
    }

    @Test("Missing token is reported")
    func missingToken() async throws {
        let store = makeStore()
        let account = try await store.login(username: "user@example.com", token: "t")
        try tokens.deleteAll()
        #expect(throws: AccountStoreError.missingToken) { try store.credentials(for: account) }
    }

    @Test("Token store failures are reported")
    func tokenStoreFailure() async throws {
        let store = makeStore()
        let account = try await store.login(username: "user@example.com", token: "t")
        tokens.failure = TestFailure()
        #expect(throws: AccountStoreError.self) { try store.credentials(for: account) }
    }

    @Test("Replace token validates and updates the profile")
    func replaceToken() async throws {
        let store = makeStore()
        let account = try await store.login(username: "user@example.com", token: "old")
        client.meResult = .success(MeUser(accountId: "account-1", name: "User A renamed"))
        try await store.replaceToken("new", for: account)
        #expect(tokens.all == ["user@example.com": "new"])
        #expect(store.accounts.first?.name == "User A renamed")
    }

    @Test("Refresh profile updates name and avatar")
    func refreshProfile() async throws {
        let store = makeStore()
        let account = try await store.login(username: "user@example.com", token: "t")
        client.meResult = .success(MeUser(accountId: "account-1", name: "User B", picture: "https://example.com/b.png"))
        try await store.refreshProfile(account)
        #expect(store.accounts.first?.name == "User B")
        #expect(store.accounts.first?.avatarURL == URL(string: "https://example.com/b.png"))
    }
}
