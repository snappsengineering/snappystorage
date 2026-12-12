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
    private let accessGroup: String?

    // A shared group needs the data protection keychain on macOS; internal so tests can check it
    var query: [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: Keychain.account]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    // MARK: Public Properties
    static let account = account(sharedAppID: Location.sharedAppID)

    // One account for every key, with the bundle id on a shared Mac so other apps' keys never match
    static func account(sharedAppID: String?) -> String {
        sharedAppID.map { "SnappyStorage.\($0)" } ?? "SnappyStorage"
    }

    // MARK: init
    // With an access group the key is shared with the app's extensions that list the same group
    init(service: String, accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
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
        guard status == errSecSuccess else { throw Keychain.error(for: status) }
        guard let data = result as? Data else { throw SnappyError.keychain(status) }
        return data
    }

    // Readable after first unlock so background work can still load
    func save(_ data: Data) throws {
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Keychain.error(for: status) }
    }

    // A missing key counts as deleted
    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Keychain.error(for: status) }
    }

    // MARK: Wipe

    // Every key SnappyStorage saved, whatever its service; each shared group is deleted on its own
    static func deleteAll(accessGroups: [String]) throws {
        for query in deleteAllQueries(accessGroups: accessGroups) {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw error(for: status) }
        }
    }

    // Internal so tests can check them without deleting real keys
    static func deleteAllQueries(accessGroups: [String]) -> [[String: Any]] {
        let all: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        return [all] + accessGroups.map { group in
            all.merging([kSecAttrAccessGroup as String: group, kSecUseDataProtectionKeychain as String: true]) { _, new in new }
        }
    }

    // Before first unlock the Keychain refuses with errSecInteractionNotAllowed
    static func error(for status: OSStatus) -> SnappyError {
        status == errSecInteractionNotAllowed ? .deviceLocked : .keychain(status)
    }
}
