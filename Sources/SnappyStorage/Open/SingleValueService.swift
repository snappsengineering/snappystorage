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
    private let files: FileStore
    private let name: String
    private let fileName: String
    private let schema = 1
    private var stored: T?
    private var isLoaded = false
    // A value that isn't Versioned stays at version 1
    private let model = T.self as? any Versioned.Type

    // MARK: Public Properties
    open var storedValue: T? { lock.withLock { stored } }

    // MARK: init
    // Stored as <name>.json next to the collections, the key lives in the Keychain as SnappyStorage.<name>
    public init(name: String = String(describing: T.self), encryptionEnabled: Bool = false, backupEnabled: Bool = false, location: Location = .local) {
        let keychain = Keychain(service: "SnappyStorage.\(name)")
        self.name = name
        self.fileName = "\(name).json"
        self.files = FileStore(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keychain), backupEnabled: backupEnabled)
    }

    init(name: String, encryptionEnabled: Bool, backupEnabled: Bool, location: Location, keyStore: KeyStore) {
        self.name = name
        self.fileName = "\(name).json"
        self.files = FileStore(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keyStore), backupEnabled: backupEnabled)
    }

    // MARK: Local DB Operations

    // Nil until a value has been saved
    @discardableResult
    open func load() async throws -> T? {
        try lock.withLock {
            try reload()
            return stored
        }
    }

    open func save(_ value: T) async throws {
        try lock.withLock {
            try loadIfNeeded()
            try files.write(encode(value), to: fileName)
            stored = value
        }
    }

    // Removes the value; with backupEnabled, restoreBackup() brings it back
    open func delete() async throws {
        try lock.withLock {
            try loadIfNeeded()
            try files.remove(fileName)
            stored = nil
        }
    }

    // Deletes the stored file without reading it, only when the app decides an unreadable file can go
    open func reset() async throws {
        try lock.withLock {
            try files.delete(fileName)
            stored = nil
            isLoaded = true
        }
    }

    // Replaces the file with the copy kept before the last write, only if that copy can be read
    open func restoreBackup() async throws {
        try lock.withLock {
            try files.restoreBackup(fileName) { _ = try decode($0) }
            try reload()
        }
    }

    // Puts back the file from before the last migration and migrates it again; a save made since then is lost
    open func restoreMigrationCopy() async throws {
        try lock.withLock {
            try files.restoreSnapshot(fileName) { _ = try decode($0) }
            try reload()
        }
    }

    // MARK: Private

    // Call while holding the lock; rewrites the file after a migration, keeping a snapshot first, or when encryption was switched on or off
    private func reload() throws {
        guard let file = try files.read(fileName) else {
            stored = nil
            isLoaded = true
            return
        }
        let (value, migrated) = try decode(file.data)
        if migrated {
            try files.writeSnapshot(file.raw, of: fileName)
            try files.write(encode(value), to: fileName)
        } else if file.needsConversion {
            try files.write(file.data, to: fileName)
        }
        stored = value
        isLoaded = true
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
