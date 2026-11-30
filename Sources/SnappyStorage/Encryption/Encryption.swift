import Foundation
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
@preconcurrency import Crypto
#endif

public struct Encryption: Sendable {

    // MARK: - Properties

    private let key: SymmetricKey

    public var symmetricKey: SymmetricKey { key }

    // MARK: - Lifecycle

    public init(key: SymmetricKey) {
        self.key = key
    }

    public init(keyString: String) {
        let hash = SHA256.hash(data: Data(keyString.utf8))
        self.key = SymmetricKey(data: hash)
    }

    #if canImport(Security)
    public init(keychain store: KeychainKeyStore) throws {
        self.key = try store.loadOrCreate()
    }
    #endif

    public static func generateKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: - Writing

    public func encrypt(_ data: Data) throws -> Data {
        do {
            return try AES.GCM.seal(data, using: key).combined! // nonce prepended in combined form
        } catch {
            throw EncryptionError.encryptionFailed(error)
        }
    }

    // MARK: - Reading

    public func decrypt(_ data: Data) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw EncryptionError.decryptionFailed(error)
        }
    }
}

extension SymmetricKey {

    // MARK: - Private

    var dataRepresentation: Data {
        withUnsafeBytes { Data($0) }
    }

    init?(dataRepresentation: Data) {
        guard !dataRepresentation.isEmpty else { return nil }
        self.init(data: dataRepresentation)
    }
}

extension Encryption? {

    // MARK: - Payload

    func sealedPayload(from data: Data) throws -> Data {
        guard let encryption = self else { return data }
        return try encryption.encrypt(data)
    }

    /// Decrypts when encryption is set. On decrypt failure returns the raw bytes so
    /// pre-encryption plaintext JSON (tolerated by historical 877d6b5) can still decode.
    /// Corrupt ciphertext that is not valid JSON will then fail at decode, which is correct.
    func openedPayload(from data: Data) throws -> Data {
        guard let encryption = self else { return data }
        do {
            return try encryption.decrypt(data)
        } catch {
            return data
        }
    }
}
