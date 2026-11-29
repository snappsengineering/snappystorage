#if canImport(Security)
import Foundation
import Security
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

protocol KeychainBackend: Sendable {
    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func delete(_ query: CFDictionary) -> OSStatus
    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus
}

struct SecItemKeychainBackend: KeychainBackend, Sendable {
    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemAdd(query, result)
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemCopyMatching(query, result)
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        SecItemDelete(query)
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        SecItemUpdate(query, attributes)
    }
}

public struct KeychainKeyStore: Sendable {

    // MARK: - Properties

    public let service: String
    public let account: String

    private let backend: KeychainBackend

    // MARK: - Lifecycle

    public init(service: String, account: String = "snappystorage.encryptionKey") {
        self.init(service: service, account: account, backend: SecItemKeychainBackend())
    }

    init(service: String, account: String, backend: KeychainBackend) {
        self.service = service
        self.account = account
        self.backend = backend
    }

    public static func forApp(
        bundleIdentifier: String,
        account: String = "snappystorage.encryptionKey"
    ) -> KeychainKeyStore {
        KeychainKeyStore(service: bundleIdentifier, account: account)
    }

    // MARK: - Writing

    @discardableResult
    public func save(_ key: SymmetricKey) throws -> SymmetricKey {
        let data = key.dataRepresentation
        let query = baseQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = backend.update(query as CFDictionary, attributes: attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return key
        }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError.saveFailed(updateStatus)
        }

        var addQuery = baseQuery()
        for (entryKey, value) in attributes {
            addQuery[entryKey] = value
        }
        let addStatus = backend.add(addQuery as CFDictionary, result: nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.saveFailed(addStatus)
        }
        return key
    }

    // MARK: - Reading

    public func load() throws -> SymmetricKey? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = backend.copyMatching(query as CFDictionary, result: &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.loadFailed(status)
        }
        guard [16, 24, 32].contains(data.count) else {
            throw KeychainError.invalidKeyData
        }
        return SymmetricKey(dataRepresentation: data)!
    }

    public func loadOrCreate() throws -> SymmetricKey {
        if let key = try load() { return key }
        let newKey = Encryption.generateKey()
        do {
            return try save(newKey)
        } catch KeychainError.saveFailed(let status) where status == errSecDuplicateItem {
            if let existing = try load() { return existing }
            throw KeychainError.saveFailed(status)
        }
    }

    // MARK: - Deletion

    public func delete() throws {
        let status = backend.delete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    // MARK: - Private

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
#endif
