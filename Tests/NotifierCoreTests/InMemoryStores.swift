import Foundation
@testable import NotifierCore

final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String] = [:]
    var failure: Error?

    init(_ tokens: [String: String] = [:]) { self.tokens = tokens }

    func token(for username: String) throws -> String? {
        if let failure { throw failure }
        return lock.withLock { tokens[username.lowercased()] }
    }
    func setToken(_ token: String, for username: String) throws {
        if let failure { throw failure }
        lock.withLock { tokens[username.lowercased()] = token }
    }
    func deleteToken(for username: String) throws {
        _ = lock.withLock { tokens.removeValue(forKey: username.lowercased()) }
    }
    func deleteAll() throws { lock.withLock { tokens = [:] } }
    var all: [String: String] { lock.withLock { tokens } }
}

final class InMemoryKeyValueStore: KeyValueStoring {
    var values: [String: Any] = [:]
    func data(forKey defaultName: String) -> Data? { values[defaultName] as? Data }
    func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
    func removeObject(forKey defaultName: String) { values[defaultName] = nil }
}

struct TestFailure: Error {}
