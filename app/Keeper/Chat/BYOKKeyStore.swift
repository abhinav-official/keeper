import Foundation
import Security

protocol BYOKKeyStore: Sendable {
    func loadKey() throws -> String?
    func saveKey(_ key: String) throws
    func deleteKey() throws
}

enum BYOKKeyStoreError: Error, Equatable, Sendable {
    case unexpectedStatus(OSStatus)
    case invalidData
}

final class KeychainBYOKKeyStore: BYOKKeyStore, @unchecked Sendable {
    private let service: String
    private let account: String

    init(service: String = "com.keeper.byok", account: String = "default") {
        self.service = service
        self.account = account
    }

    func loadKey() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw BYOKKeyStoreError.unexpectedStatus(status) }
        guard let data = item as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            throw BYOKKeyStoreError.invalidData
        }
        return key
    }

    func saveKey(_ key: String) throws {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let update = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
            guard update == errSecSuccess else { throw BYOKKeyStoreError.unexpectedStatus(update) }
        } else if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw BYOKKeyStoreError.unexpectedStatus(addStatus) }
        } else {
            throw BYOKKeyStoreError.unexpectedStatus(status)
        }
    }

    func deleteKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BYOKKeyStoreError.unexpectedStatus(status)
        }
    }
}

/// Test-only in-memory key store. Not used by production code.
final class InMemoryBYOKKeyStore: BYOKKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?

    init(key: String? = nil) { self.key = key }

    func loadKey() throws -> String? { lock.lock(); defer { lock.unlock() }; return key }
    func saveKey(_ key: String) throws { lock.lock(); self.key = key; lock.unlock() }
    func deleteKey() throws { lock.lock(); key = nil; lock.unlock() }
}
