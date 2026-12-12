import CryptoKit
import Foundation

// MARK: - AES

enum SnappyAES {

    // AES-256-GCM, nonce is prepended to the ciphertext
    static func encrypt(_ data: Data, key: SymmetricKey) throws -> Data {
        guard let combined = try? AES.GCM.seal(data, using: key).combined else { throw SnappyError.encryptionFailed }
        return combined
    }

    static func decrypt(_ data: Data, key: SymmetricKey) throws -> Data {
        guard let box = try? AES.GCM.SealedBox(combined: data), let opened = try? AES.GCM.open(box, using: key) else { throw SnappyError.decryptionFailed }
        return opened
    }
}
