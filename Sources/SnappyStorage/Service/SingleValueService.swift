import Foundation

open class SingleValueService<T: Codable> {

    // MARK: - Properties

    private let storage: Storage

    // MARK: - Lifecycle

    // One JSON file holding a single value, such as settings.
    public init(destination: Destination = .local(.applicationSupportDirectory), fileName: String) {
        storage = Storage(destination: destination, fileName: "\(fileName).json")
    }

    init(storage: Storage) {
        self.storage = storage
    }

    // MARK: - Reading

    // The saved value, or nil when nothing has been saved yet. Throws when the file can't be read.
    open func load() throws -> T? {
        try storage.read(T.self)
    }

    // MARK: - Writing

    open func save(_ value: T) throws {
        try storage.write(value)
    }

    // MARK: - Deletion

    open func remove() throws {
        try storage.remove()
    }
}
