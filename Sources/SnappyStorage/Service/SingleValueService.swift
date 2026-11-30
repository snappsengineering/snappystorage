import Foundation

public enum SingleValueLoadState: Sendable, Equatable {
    case notRead
    case present
    case missing
    case failed
}

open class SingleValueService<T: Codable> {

    // MARK: - Properties

    private let persistence: Persistence
    public private(set) var lastError: Error?
    public private(set) var lastLoadState: SingleValueLoadState = .notRead

    public var loadError: Error? {
        lastLoadState == .failed ? lastError : nil
    }

    // MARK: - Lifecycle

    public init(
        destination: Destination = .local(.applicationSupportDirectory),
        fileName: String,
        fileExtension: String = "json",
        jsonEncoder: JSONEncoder = JSONEncoder(),
        jsonDecoder: JSONDecoder = JSONDecoder(),
        encryption: Encryption? = nil
    ) {
        self.persistence = Persistence(
            destination: destination,
            fileName: fileName,
            fileExtension: fileExtension,
            encoder: jsonEncoder,
            decoder: jsonDecoder,
            encryption: encryption
        )
    }

    // MARK: - Loading

    /// Reads the value from disk. Returns `nil` when no file exists. Throws on decode/decrypt failure and sets `lastLoadState` / `lastError`.
    public func load() throws -> T? {
        do {
            let value = try persistence.read(T.self)
            lastLoadState = .present
            lastError = nil
            return value
        } catch StorageError.fileDoesNotExist {
            lastLoadState = .missing
            lastError = nil
            return nil
        } catch {
            lastLoadState = .failed
            lastError = error
            StorageLog.warning("SingleValueService load failed: \(error.localizedDescription)", category: "SingleValue")
            throw error
        }
    }

    // MARK: - Writing

    /// Writes the value. Refuses to overwrite the file when a prior `load()` failed
    /// (`lastLoadState == .failed`), matching collection write-blocking.
    public func save(_ value: T) throws {
        guard lastLoadState != .failed else {
            throw StorageError.writeBlockedWhileLoadFailed
        }
        try persistence.write(value)
        lastError = nil
        lastLoadState = .present
    }

    // MARK: - Deletion

    public func remove() throws {
        try persistence.remove()
        lastError = nil
        lastLoadState = .missing
    }

    // MARK: - Backup

    public func backupFile(suffix: String = "bak") throws -> URL? {
        try persistence.createBackup(suffix: suffix)
    }
}
