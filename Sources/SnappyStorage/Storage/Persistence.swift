import Foundation

/// JSON encode/decode and encryption for one on-disk file; shared by collection and single-value services.
struct Persistence: Sendable {

    // MARK: - Properties

    private let storage: Storage
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let encryption: Encryption?

    /// Invoked at the start of each `readCollection` call (for tests).
    internal var readCollectionProbe: (@Sendable () -> Void)?

    // MARK: - Lifecycle

    init(
        destination: Destination,
        fileName: String,
        fileExtension: String,
        encoder: JSONEncoder,
        decoder: JSONDecoder,
        encryption: Encryption?
    ) {
        self.storage = Storage(location: Location(
            destination: destination,
            file: File(name: fileName, fileExtension: fileExtension)
        ))
        self.encoder = encoder
        self.decoder = decoder
        self.encryption = encryption
    }

    // MARK: - Reading

    func read<T: Decodable>(_ type: T.Type) throws -> T {
        let payload = try storage.read()
        let data = try encryption.openedPayload(from: payload)
        return try decoder.decodePayload(type, from: data)
    }

    func readCollection<T: Storable>(_ type: T.Type) throws -> [T] {
        readCollectionProbe?()
        let payload = try storage.read()
        let data = try encryption.openedPayload(from: payload)
        let defaults = T.migrationDefaults
        guard !defaults.isEmpty else {
            return try decoder.decodePayload([T].self, from: data)
        }
        return try decoder.decodePayload([T].self, from: Self.applying(defaults, to: data))
    }

    // MARK: - Writing

    func write<T: Encodable>(_ value: T) throws {
        onWriteProbe?()
        let data = try encoder.encodePayload(value)
        try storage.write(try encryption.sealedPayload(from: data))
    }

    internal var onWriteProbe: (@Sendable () -> Void)?

    // MARK: - Deletion

    func remove() throws {
        try storage.remove()
    }

    // MARK: - Backup

    @discardableResult
    func createBackup(suffix: String = "bak") throws -> URL? {
        try storage.createBackup(suffix: suffix)
    }

    // MARK: - Private

    private static func applying(_ defaults: [String: Any], to data: Data) -> Data {
        guard let objects = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return data
        }
        let merged = objects.map { object in
            defaults.reduce(into: object) { result, entry in
                if result[entry.key] == nil || result[entry.key] is NSNull {
                    result[entry.key] = entry.value
                }
            }
        }
        guard JSONSerialization.isValidJSONObject(merged),
              let migrated = try? JSONSerialization.data(withJSONObject: merged) else {
            return data
        }
        return migrated
    }
}
