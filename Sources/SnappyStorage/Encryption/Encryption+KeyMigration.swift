import Foundation

#if canImport(Security)
extension Encryption {

    // MARK: - Lifecycle

    public static func migrateKeyStringToKeychain(
        _ keyString: String,
        store: KeychainKeyStore
    ) throws -> Encryption {
        let derived = Encryption(keyString: keyString)
        try store.save(derived.symmetricKey)
        return try Encryption(keychain: store)
    }
}
#endif
