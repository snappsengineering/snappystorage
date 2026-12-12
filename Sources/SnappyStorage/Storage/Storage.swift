import Foundation

// MARK: - File

// Versioned wrapper around the stored items
private struct File<Item: Codable>: Codable {
    let type: String
    let schema: Int
    // The model's version, always 1 until migrations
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

    // A missing file is an empty store, needsConversion when the file is in the other format
    func read() throws -> (items: [T], needsConversion: Bool) {
        guard let file = try files.read(fileName) else { return ([], false) }
        return (try decode(file.data), file.needsConversion)
    }

    func write(_ items: [T]) throws {
        try files.write(JSONFile.encode(File(type: T.storageName, schema: schema, version: 1, items: items)), to: fileName)
    }

    // A missing file counts as deleted, the backup is kept
    func delete() throws {
        try files.delete(fileName)
    }

    // Checks the backup can be read before it replaces the file
    func restoreBackup() throws {
        try files.restoreBackup(fileName) { _ = try decode($0) }
    }

    // MARK: Private

    private func decode(_ data: Data) throws -> [T] {
        let file = try JSONFile.decode(File<T>.self, from: data, type: T.storageName, schema: schema)
        // SnappyStorage never writes duplicate ids, so one means the file was changed elsewhere
        guard Set(file.items.map(\.id)).count == file.items.count else { throw SnappyError.corrupted }
        return file.items
    }
}
