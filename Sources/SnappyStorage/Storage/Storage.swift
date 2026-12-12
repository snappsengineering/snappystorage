import Foundation

// MARK: - File

// Versioned wrapper around the stored items
private struct File<Item: Codable>: Codable {
    let type: String
    let schema: Int
    let version: Int
    let items: [Item]
}

// MARK: - Storage

final class Storage<T: Storable> {

    // MARK: Private Properties
    private let files: FileStore
    private let schema = 1
    private let fileName = "\(T.storageName).json"

    // MARK: init
    init(location: Location, crypt: Crypt, backupEnabled: Bool) {
        self.files = FileStore(location: location, crypt: crypt, backupEnabled: backupEnabled)
    }

    // MARK: Local DB Operations

    // A missing file is an empty store; needsRewrite when it was migrated or is in the other format, snapshot holds the bytes from before a migration
    func read() throws -> (items: [T], needsRewrite: Bool, snapshot: Data?) {
        guard let file = try files.read(fileName) else { return ([], false, nil) }
        let decoded = try decode(file.data)
        return (decoded.items, file.needsConversion || decoded.migrated, decoded.migrated ? file.raw : nil)
    }

    func write(_ items: [T]) throws {
        try files.write(JSONFile.encode(File(type: T.storageName, schema: schema, version: T.version, items: items)), to: fileName)
    }

    // Written before the migrated file, so a failed write still leaves the old file in place
    func writeSnapshot(_ raw: Data) throws {
        try files.writeSnapshot(raw, of: fileName)
    }

    // A missing file counts as deleted, the backup is kept
    func delete() throws {
        try files.delete(fileName)
    }

    // Checks the backup can be read before it replaces the file
    func restoreBackup() throws {
        try files.restoreBackup(fileName) { _ = try decode($0) }
    }

    // Puts back the file from before the last migration, the next read migrates it again
    func restoreSnapshot() throws {
        try files.restoreSnapshot(fileName) { _ = try decode($0) }
    }

    // MARK: Private

    private func decode(_ data: Data) throws -> (items: [T], migrated: Bool) {
        let (file, migrated) = try JSONFile.decode(File<T>.self, from: data, type: T.storageName, schema: schema, model: T.self, body: .items)
        // SnappyStorage never writes duplicate ids, so one means the file was changed elsewhere
        guard Set(file.items.map(\.id)).count == file.items.count else { throw SnappyError.corrupted }
        return (file.items, migrated)
    }
}
