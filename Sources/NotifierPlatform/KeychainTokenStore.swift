import Foundation
import NotifierCore
import Security

public struct KeychainError: Error, Equatable, CustomStringConvertible {
    public let status: OSStatus
    public init(status: OSStatus) { self.status = status }
    public var description: String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
        return "KeychainError(\(status): \(message))"
    }
}

/// API tokens in the login keychain as generic passwords (plan 6.4, 8.4).
///
/// The data protection keychain is not used: it needs the `keychain-access-groups`
/// entitlement and a provisioning profile, which ad-hoc signed builds do not have.
/// `kSecAttrAccessible` is not set because it only applies to the data protection keychain.
public struct KeychainTokenStore: TokenStore {
    public let service: String

    public init(service: String) {
        self.service = service
    }

    private func baseQuery(_ username: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let username { query[kSecAttrAccount as String] = username.lowercased() }
        return query
    }

    public func token(for username: String) throws -> String? {
        var query = baseQuery(username)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    public func setToken(_ token: String, for username: String) throws {
        let data = Data(token.utf8)
        let status = SecItemUpdate(baseQuery(username) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var add = baseQuery(username)
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "\(service) API token"
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default:
            throw KeychainError(status: status)
        }
    }

    public func deleteToken(for username: String) throws {
        let status = SecItemDelete(baseQuery(username) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    public func deleteAll() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

extension UserDefaults: KeyValueStoring {}
