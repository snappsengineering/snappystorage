import CryptoKit
import Foundation
import Security

// MARK: - Crypt

// Not locked itself, Service calls it while holding its lock
final class Crypt {

    // MARK: Public Properties
    let isEnabled: Bool

    // MARK: Private Properties
    private let keyStore: KeyStore
    private var cachedKey: SymmetricKey?
    private let wipes: WipeCounter
    private var seenWipe: Int
    private static let marker = Data("SNAPPYAES1".utf8)

    // MARK: init
    init(isEnabled: Bool, keyStore: KeyStore, wipes: WipeCounter = .shared) {
        self.isEnabled = isEnabled
        self.keyStore = keyStore
        self.wipes = wipes
        self.seenWipe = wipes.current
    }

    // MARK: Crypt Operations

    // Plain data passes through when encryption is off
    func encrypt(_ data: Data) throws -> Data {
        guard isEnabled else { return data }
        return try Crypt.marker + SnappyAES.encrypt(data, key: key())
    }

    // Encrypted files start with the marker, anything else is not ours to decrypt
    static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: marker)
    }

    // Works even when encryption is off, so an encrypted file can be converted back
    func decrypt(_ data: Data) throws -> Data {
        guard Crypt.isEncrypted(data) else { throw SnappyError.corrupted }
        guard let key = try existingKey() else { throw SnappyError.keyNotFound }
        return try SnappyAES.decrypt(data.dropFirst(Crypt.marker.count), key: key)
    }

    // Anything without the marker is plain and left to the caller to decode; needsConversion when it is in the other format
    func open(_ raw: Data) throws -> (data: Data, needsConversion: Bool) {
        let isPlain = !Crypt.isEncrypted(raw)
        let data = isPlain ? raw : try decrypt(raw)
        return (data, isPlain == isEnabled)
    }

    // MARK: Private

    // Creates and saves the key on first use
    private func key() throws -> SymmetricKey {
        if let key = try existingKey() { return key }
        let key = SymmetricKey(size: .bits256)
        do {
            try keyStore.save(key.withUnsafeBytes { Data($0) })
        } catch SnappyError.keychain(errSecDuplicateItem) {
            // Another service saved a key first, use that one
            guard let saved = try existingKey() else { throw SnappyError.keyNotFound }
            return saved
        }
        cachedKey = key
        return key
    }

    // A key cached before a wipe was deleted with it
    private func existingKey() throws -> SymmetricKey? {
        if seenWipe != wipes.current {
            seenWipe = wipes.current
            cachedKey = nil
        }
        if let cachedKey { return cachedKey }
        guard let data = try keyStore.read() else { return nil }
        cachedKey = SymmetricKey(data: data)
        return cachedKey
    }
}
