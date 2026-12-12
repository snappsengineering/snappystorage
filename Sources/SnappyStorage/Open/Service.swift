import Foundation

// MARK: - Protocol

public protocol ServiceProtocol {
    associatedtype T: Storable

    var storedObjects: [T] { get }

    func load() async throws -> [T]
    func fetch(with id: T.ID) -> T?
    func fetch(where isIncluded: (T) -> Bool) -> [T]
    func fetch(matching predicate: Predicate<T>) throws -> [T]
    func save(_ object: T) async throws
    func save(_ objects: [T]) async throws
    func delete(_ object: T) async throws
    func delete(_ objects: [T]) async throws
    func reset() async throws
    func restoreBackup() async throws
    func restoreMigrationCopy() async throws
}

// MARK: - Service

open class Service<T: Storable>: ServiceProtocol, @unchecked Sendable {

    // MARK: Private Properties
    private let lock = NSLock()
    private let storage: Storage<T>
    private var stored: [T.ID: T] = [:]
    private var isLoaded = false

    // MARK: Public Properties
    open var storedObjects: [T] { lock.withLock { T.sorted(stored.values) } }

    // MARK: init
    // The key lives in the Keychain, one per storageName
    public init(encryptionEnabled: Bool = false, backupEnabled: Bool = false, location: Location = .local) {
        let keychain = Keychain(service: "SnappyStorage.\(T.storageName)")
        self.storage = Storage(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keychain), backupEnabled: backupEnabled)
    }

    init(encryptionEnabled: Bool, backupEnabled: Bool, location: Location, keyStore: KeyStore) {
        self.storage = Storage(location: location, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keyStore), backupEnabled: backupEnabled)
    }

    // MARK: Local DB Operations

    // First launch returns an empty list
    @discardableResult
    open func load() async throws -> [T] {
        try lock.withLock {
            try reload()
            return T.sorted(stored.values)
        }
    }

    open func fetch(with id: T.ID) -> T? {
        lock.withLock { stored[id] }
    }

    open func fetch(where isIncluded: (T) -> Bool) -> [T] {
        storedObjects.filter(isIncluded)
    }

    open func fetch(matching predicate: Predicate<T>) throws -> [T] {
        try storedObjects.filter(predicate)
    }

    // Inserts or updates by id
    open func save(_ object: T) async throws {
        try await save([object])
    }

    open func save(_ objects: [T]) async throws {
        try lock.withLock {
            try loadIfNeeded()
            var updated = stored
            for object in objects { updated[object.id] = object }
            try persist(updated)
        }
    }

    open func delete(_ object: T) async throws {
        try await delete([object])
    }

    open func delete(_ objects: [T]) async throws {
        try lock.withLock {
            try loadIfNeeded()
            var updated = stored
            for object in objects { updated[object.id] = nil }
            try persist(updated)
        }
    }

    // Deletes the stored file and starts empty, only when the app decides an unreadable file can go
    open func reset() async throws {
        try lock.withLock {
            try storage.delete()
            stored = [:]
            isLoaded = true
        }
    }

    // Replaces the file with the copy kept before the last write, only if that copy can be read
    open func restoreBackup() async throws {
        try lock.withLock {
            try storage.restoreBackup()
            try reload()
        }
    }

    // Puts back the file from before the last migration and migrates it again; saves made since then are lost
    open func restoreMigrationCopy() async throws {
        try lock.withLock {
            try storage.restoreSnapshot()
            try reload()
        }
    }

    // MARK: Private

    // Call while holding the lock; rewrites the file after a migration, keeping a snapshot first, or when encryption was switched on or off
    private func reload() throws {
        let (items, needsRewrite, snapshot) = try storage.read()
        let loaded = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        if let snapshot { try storage.writeSnapshot(snapshot) }
        if needsRewrite { try storage.write(T.sorted(loaded.values)) }
        stored = loaded
        isLoaded = true
    }

    // Writes before a load would otherwise replace the file with only the new objects
    private func loadIfNeeded() throws {
        guard !isLoaded else { return }
        try reload()
    }

    // Memory changes only after the file is written
    private func persist(_ updated: [T.ID: T]) throws {
        try storage.write(T.sorted(updated.values))
        stored = updated
    }
}
