import Foundation
import Security

// MARK: - Protocol

protocol KeyStore: AnyObject {
    func read() throws -> Data?
    func save(_ data: Data) throws
}

// MARK: - Keychain

final class Keychain: KeyStore {

    // MARK: Private Properties
    private let service: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: Keychain.account]
    }

    // MARK: Public Properties
    static let account = account(sharedAppID: Location.sharedAppID)

    // One account for every key, with the bundle id on a shared Mac so other apps' keys never match
    static func account(sharedAppID: String?) -> String {
        sharedAppID.map { "SnappyStorage.\($0)" } ?? "SnappyStorage"
    }

    // MARK: init
    init(service: String) {
        self.service = service
    }

    // MARK: Keychain Operations

    // Nil when no key has been saved yet
    func read() throws -> Data? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw SnappyError.keychain(status) }
        return data
    }

    // Readable after first unlock so background work can still load
    func save(_ data: Data) throws {
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw SnappyError.keychain(status) }
    }

    // A missing key counts as deleted
    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SnappyError.keychain(status) }
    }
}
