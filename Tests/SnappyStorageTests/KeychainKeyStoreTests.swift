#if canImport(Security)
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
import Security
import XCTest
@testable import SnappyStorage

final class KeychainKeyStoreTests: XCTestCase {

    // MARK: - Properties

    private var store: KeychainKeyStore!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        store = KeychainKeyStore(
            service: "com.snapps.snappystorage.tests",
            account: "key-\(UUID().uuidString)"
        )
        try? store.delete()
    }

    override func tearDown() {
        try? store?.delete()
        super.tearDown()
    }

    func testSaveLoadRoundTrip() throws {
        let key = Encryption.generateKey()
        try store.save(key)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertEqual(keyData(key), keyData(loaded))
    }

    func testLoadOrCreateCreatesOnce() throws {
        let first = try store.loadOrCreate()
        let second = try store.loadOrCreate()
        XCTAssertEqual(keyData(first), keyData(second))
    }

    func testEncryptionKeychainInit() throws {
        let encryption = try Encryption(keychain: store)
        let data = Data("keychain".utf8)
        let encrypted = try encryption.encrypt(data)
        let again = try Encryption(keychain: store)
        XCTAssertEqual(try again.decrypt(encrypted), data)
    }

    func testDeleteRemovesKey() throws {
        _ = try store.loadOrCreate()
        try store.delete()
        XCTAssertNil(try store.load())
    }

    func testDeleteIsIdempotentWhenNothingStored() throws {
        // Nothing saved yet (setUp already deletes) — deleting again must not throw.
        XCTAssertNoThrow(try store.delete())
    }

    func testLoadRejectsInvalidKeyLength() {
        let backend = FakeKeychainBackend(copyMatchingStatus: errSecSuccess, storedData: Data(repeating: 0xAB, count: 10))
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.load()) { error in
            guard case KeychainError.invalidKeyData = error else {
                return XCTFail("Expected invalidKeyData, got \(error)")
            }
        }
    }

    func testRealKeychainSaveCreatesItemWhenNoneExists() throws {
        let id = UUID().uuidString
        let store = KeychainKeyStore(service: "snappy-coverage-\(id)", account: id)
        defer { try? store.delete() }
        _ = try store.save(Encryption.generateKey())
        XCTAssertNotNil(try store.load())
    }

    func testSaveCreatesItemWhenNoneExists() throws {
        let backend = FakeKeychainBackend()
        let store = KeychainKeyStore(service: "test", account: "add-path", backend: backend)
        let key = Encryption.generateKey()
        try store.save(key)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertEqual(keyData(key), keyData(loaded))
    }

    func testLoadOrCreateRecoversFromDuplicateInsertRace() throws {
        let existing = Encryption.generateKey()
        let backend = RaceDuplicateKeychainBackend(existingData: existing.dataRepresentation)
        let store = KeychainKeyStore(service: "race", account: "race", backend: backend)
        let result = try store.loadOrCreate()
        XCTAssertEqual(keyData(result), keyData(existing))
    }

    func testLoadOrCreatePropagatesDuplicateWhenReloadFails() throws {
        let backend = OrphanDuplicateKeychainBackend()
        let store = KeychainKeyStore(service: "race", account: "orphan", backend: backend)
        XCTAssertThrowsError(try store.loadOrCreate()) { error in
            guard case KeychainError.saveFailed(let status) = error, status == errSecDuplicateItem else {
                return XCTFail("Expected duplicate saveFailed, got \(error)")
            }
        }
    }

    func testSaveUsesUpdateWhenKeyAlreadyStored() throws {
        let backend = FakeKeychainBackend()
        let store = KeychainKeyStore(service: "test", account: "update", backend: backend)
        let first = Encryption.generateKey()
        try store.save(first)
        let second = Encryption.generateKey()
        try store.save(second)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertEqual(keyData(second), keyData(loaded))
    }

    func testForAppFactory() {
        let store = KeychainKeyStore.forApp(bundleIdentifier: "com.snapps.test")
        XCTAssertEqual(store.service, "com.snapps.test")
        XCTAssertEqual(store.account, "snappystorage.encryptionKey")
    }

    func testSaveFailedWhenAddFails() {
        let backend = FakeKeychainBackend(
            deleteStatus: errSecSuccess,
            addStatus: errSecDuplicateItem
        )
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.save(Encryption.generateKey())) { error in
            guard case KeychainError.saveFailed = error else {
                return XCTFail("Expected saveFailed, got \(error)")
            }
        }
    }

    func testLoadFailedWhenCopyMatchingFails() {
        let backend = FakeKeychainBackend(copyMatchingStatus: errSecAuthFailed)
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.load()) { error in
            guard case KeychainError.loadFailed = error else {
                return XCTFail("Expected loadFailed, got \(error)")
            }
        }
    }

    func testDeleteFailedOnExplicitDelete() {
        let backend = FakeKeychainBackend(deleteStatus: errSecAuthFailed)
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.delete()) { error in
            guard case KeychainError.deleteFailed = error else {
                return XCTFail("Expected deleteFailed, got \(error)")
            }
        }
    }

    func testSaveFailedWhenUpdateFails() {
        let backend = FakeKeychainBackend(updateStatus: errSecAuthFailed)
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.save(Encryption.generateKey())) { error in
            guard case KeychainError.saveFailed = error else {
                return XCTFail("Expected saveFailed, got \(error)")
            }
        }
    }

    func testInvalidKeyDataWhenStoredBytesAreEmpty() {
        let backend = FakeKeychainBackend(
            copyMatchingStatus: errSecSuccess,
            storedData: Data()
        )
        let store = KeychainKeyStore(service: "test", account: "acct", backend: backend)
        XCTAssertThrowsError(try store.load()) { error in
            guard case KeychainError.invalidKeyData = error else {
                return XCTFail("Expected invalidKeyData, got \(error)")
            }
        }
    }

    private func keyData(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }
}

private final class OrphanDuplicateKeychainBackend: KeychainBackend, @unchecked Sendable {
    private var saveAttempted = false

    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        _ = query
        saveAttempted = true
        return errSecDuplicateItem
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        _ = query
        return errSecItemNotFound
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        _ = query
        return errSecSuccess
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        _ = query
        _ = attributes
        return errSecItemNotFound
    }
}

private final class RaceDuplicateKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let existingData: Data
    private var saveAttempted = false

    init(existingData: Data) {
        self.existingData = existingData
    }

    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        _ = query
        saveAttempted = true
        return errSecDuplicateItem
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        _ = query
        guard saveAttempted else { return errSecItemNotFound }
        result?.pointee = existingData as CFTypeRef
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        _ = query
        return errSecSuccess
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        _ = query
        _ = attributes
        return errSecItemNotFound
    }
}

private final class FakeKeychainBackend: KeychainBackend, @unchecked Sendable {
    var deleteStatus: OSStatus
    var addStatus: OSStatus
    var updateStatus: OSStatus?
    var copyMatchingStatus: OSStatus
    var storedData: Data?

    init(
        deleteStatus: OSStatus = errSecSuccess,
        addStatus: OSStatus = errSecSuccess,
        updateStatus: OSStatus? = nil,
        copyMatchingStatus: OSStatus = errSecItemNotFound,
        storedData: Data? = nil
    ) {
        self.deleteStatus = deleteStatus
        self.addStatus = addStatus
        self.updateStatus = updateStatus
        self.copyMatchingStatus = copyMatchingStatus
        self.storedData = storedData
    }

    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard addStatus == errSecSuccess else { return addStatus }
        if let data = (query as NSDictionary)[kSecValueData as String] as? Data {
            storedData = data
        }
        return addStatus
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let storedData else {
            return copyMatchingStatus == errSecSuccess ? errSecItemNotFound : copyMatchingStatus
        }
        if copyMatchingStatus != errSecSuccess && copyMatchingStatus != errSecItemNotFound {
            return copyMatchingStatus
        }
        result?.pointee = storedData as CFTypeRef
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else { return deleteStatus }
        storedData = nil
        return deleteStatus
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        if let updateStatus { return updateStatus }
        guard storedData != nil else { return errSecItemNotFound }
        if let data = (attributes as NSDictionary)[kSecValueData as String] as? Data {
            storedData = data
            return errSecSuccess
        }
        return errSecParam
    }
}
#endif
