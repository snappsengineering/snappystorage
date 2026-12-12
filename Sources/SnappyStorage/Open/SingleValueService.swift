import Foundation

// MARK: - Protocol

public protocol SingleValueServiceProtocol {
    associatedtype T: Codable & Sendable

    var storedValue: T? { get }

    func load() async throws -> T?
    func save(_ value: T) async throws
    func delete() async throws
    func reset() async throws
    func restoreBackup() async throws
    func restoreMigrationCopy() async throws
}

// MARK: - File

// Versioned wrapper around the stored value
private struct ValueFile<Value: Codable>: Codable {
    let type: String
    let schema: Int
    let version: Int
    let value: Value
}

// MARK: - SingleValueService

open class SingleValueService<T: Codable & Sendable>: SingleValueServiceProtocol, @unchecked Sendable {

    // MARK: Private Properties
    private let lock = NSLock()
    private let store: ByteStore
    private let name: String
    private let key: String
    private let schema = 1
    private var stored: T?
    private var isLoaded = false
    private let wipes: WipeCounter
    private var seenWipe: Int
    // A value that isn't Versioned stays at version 1
    private let model = T.self as? any Versioned.Type

    // MARK: Public Properties
    open var storedValue: T? { lock.withLock { forgetIfWiped(); return stored } }

    // MARK: init
    // Stored as <name>.json next to the collections, the key lives in the Keychain as SnappyStorage.<name>
    public init(name: String = String(describing: T.self), encryptionEnabled: Bool = false, backupEnabled: Bool = false, location: Location = .local) {
        let keychain = Keychain(service: "SnappyStorage.\(name)")
        self.name = name
        self.key = "\(name).json"
        self.store = FileStore(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keychain), backupEnabled: backupEnabled)
        self.wipes = .shared
        self.seenWipe = WipeCounter.shared.current
    }

    // Kept in UserDefaults as SnappyStorage.<name>, without backups; pass a suite to share it with extensions, and a keychain access group so they can decrypt it too
    public init(name: String = String(describing: T.self), userDefaults: UserDefaults, encryptionEnabled: Bool = false, keychainAccessGroup: String? = nil) {
        let keychain = Keychain(service: "SnappyStorage.\(name)", accessGroup: keychainAccessGroup)
        self.name = name
        self.key = name
        self.store = DefaultsStore(defaults: userDefaults, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keychain))
        self.wipes = .shared
        self.seenWipe = WipeCounter.shared.current
    }

    convenience init(name: String, userDefaults: UserDefaults, encryptionEnabled: Bool, keyStore: KeyStore, wipes: WipeCounter = .shared) {
        self.init(name: name, key: name, store: DefaultsStore(defaults: userDefaults, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keyStore, wipes: wipes)), wipes: wipes)
    }

    convenience init(name: String, encryptionEnabled: Bool, backupEnabled: Bool, location: Location, keyStore: KeyStore, wipes: WipeCounter = .shared) {
        self.init(name: name, key: "\(name).json", store: FileStore(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keyStore, wipes: wipes), backupEnabled: backupEnabled), wipes: wipes)
    }

    private init(name: String, key: String, store: ByteStore, wipes: WipeCounter) {
        self.name = name
        self.key = key
        self.store = store
        self.wipes = wipes
        self.seenWipe = wipes.current
    }

    // MARK: Local DB Operations

    // Nil until a value has been saved
    @discardableResult
    open func load() async throws -> T? {
        try lock.withLock {
            forgetIfWiped()
            try reload()
            return stored
        }
    }

    open func save(_ value: T) async throws {
        try lock.withLock {
            forgetIfWiped()
            try loadIfNeeded()
            try store.write(encode(value), to: key)
            stored = value
        }
    }

    // Removes the value; with backupEnabled, restoreBackup() brings it back
    open func delete() async throws {
        try lock.withLock {
            forgetIfWiped()
            try loadIfNeeded()
            try store.remove(key)
            stored = nil
        }
    }

    // Deletes the stored file without reading it, only when the app decides an unreadable file can go
    open func reset() async throws {
        try lock.withLock {
            forgetIfWiped()
            try store.delete(key)
            stored = nil
            isLoaded = true
        }
    }

    // Replaces the file with the copy kept before the last write, only if that copy can be read
    open func restoreBackup() async throws {
        try lock.withLock {
            forgetIfWiped()
            try store.restoreBackup(key) { _ = try decode($0) }
            try reload()
        }
    }

    // Puts back the file from before the last migration and migrates it again; a save made since then is lost
    open func restoreMigrationCopy() async throws {
        try lock.withLock {
            forgetIfWiped()
            try store.restoreSnapshot(key) { _ = try decode($0) }
            try reload()
        }
    }

    // MARK: Private

    // Call while holding the lock; rewrites the file after a migration, keeping a snapshot first, or when encryption was switched on or off
    private func reload() throws {
        guard let file = try store.read(key) else {
            stored = nil
            isLoaded = true
            return
        }
        let (value, migrated) = try decode(file.data)
        if migrated {
            try store.writeSnapshot(file.raw, of: key)
            try store.write(encode(value), to: key)
        } else if file.needsConversion {
            try store.write(file.data, to: key)
        }
        stored = value
        isLoaded = true
    }

    // Call while holding the lock; after a wipe the value is dropped and the next write loads the empty store first
    private func forgetIfWiped() {
        guard seenWipe != wipes.current else { return }
        seenWipe = wipes.current
        stored = nil
        isLoaded = false
    }

    // A write never replaces a file that could not be read
    private func loadIfNeeded() throws {
        guard !isLoaded else { return }
        try reload()
    }

    private func encode(_ value: T) throws -> Data {
        try JSONFile.encode(ValueFile(type: name, schema: schema, version: model?.version ?? 1, value: value))
    }

    private func decode(_ data: Data) throws -> (value: T, migrated: Bool) {
        let (file, migrated) = try JSONFile.decode(ValueFile<T>.self, from: data, type: name, schema: schema, model: model, body: .value)
        return (file.value, migrated)
    }
}
