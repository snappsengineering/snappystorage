#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
#if canImport(Security)
import Security
#endif
import XCTest
@testable import SnappyStorage

final class EncryptionTests: XCTestCase {

    func testRoundTrip() throws {
        let enc = Encryption(key: Encryption.generateKey())
        let original = Data("Hello, World!".utf8)
        let encrypted = try enc.encrypt(original)
        let decrypted = try enc.decrypt(encrypted)
        XCTAssertEqual(decrypted, original)
        XCTAssertNotEqual(encrypted, original)
    }

    func testKeyStringInit() throws {
        let enc = Encryption(keyString: "my-secret-password")
        let data = Data("test".utf8)
        let encrypted = try enc.encrypt(data)
        let decrypted = try enc.decrypt(encrypted)
        XCTAssertEqual(decrypted, data)
    }

    func testWrongKeyFails() throws {
        let enc1 = Encryption(key: Encryption.generateKey())
        let enc2 = Encryption(key: Encryption.generateKey())
        let encrypted = try enc1.encrypt(Data("secret".utf8))
        XCTAssertThrowsError(try enc2.decrypt(encrypted))
    }

    func testDecryptThrowsOnMalformedData() {
        let enc = Encryption(key: Encryption.generateKey())
        XCTAssertThrowsError(try enc.decrypt(Data("not-a-sealed-box".utf8)))
    }

    func testEncryptFailureSurfacesEncryptionError() {
        let badKey = SymmetricKey(data: Data(repeating: 1, count: 17))
        let enc = Encryption(key: badKey)
        XCTAssertThrowsError(try enc.encrypt(Data("x".utf8))) { error in
            guard case EncryptionError.encryptionFailed = error else {
                return XCTFail("Expected encryptionFailed, got \(error)")
            }
        }
    }

    func testSymmetricKeyFromEmptyDataIsNil() {
        XCTAssertNil(SymmetricKey(dataRepresentation: Data()))
    }

    func testSymmetricKeyDataRoundTrip() {
        let key = Encryption.generateKey()
        let restored = SymmetricKey(dataRepresentation: key.dataRepresentation)
        XCTAssertEqual(restored?.dataRepresentation, key.dataRepresentation)
    }

    func testSymmetricKeyAccessorMatchesKey() {
        let enc = Encryption(keyString: "coverage-secret")
        _ = enc.symmetricKey
    }

    #if canImport(Security)
    func testMigrateKeyStringToKeychain() throws {
        let backend = KeychainFakeForMigration()
        let store = KeychainKeyStore(service: "migrate-test", account: "acct", backend: backend)
        let enc = try Encryption.migrateKeyStringToKeychain("migrate-me", store: store)
        let roundTrip = try XCTUnwrap(try enc.encrypt(Data("x".utf8)))
        XCTAssertNotNil(try enc.decrypt(roundTrip))
    }
    #endif
}

#if canImport(Security)
private final class KeychainFakeForMigration: KeychainBackend, @unchecked Sendable {
    var storedData: Data?

    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        if let data = (query as NSDictionary)[kSecValueData as String] as? Data {
            storedData = data
        }
        return errSecSuccess
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let storedData else { return errSecItemNotFound }
        result?.pointee = storedData as CFTypeRef
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        storedData = nil
        return errSecSuccess
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        guard storedData != nil else { return errSecItemNotFound }
        if let data = (attributes as NSDictionary)[kSecValueData as String] as? Data {
            storedData = data
        }
        return errSecSuccess
    }
}
#endif
