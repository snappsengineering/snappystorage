import Foundation

open class Service<T: Storable> {

    // MARK: - Properties

    private let storage: Storage

    public private(set) var collection: Set<T> = []

    // Set when the file exists but couldn't be read. The file is left as it is and nothing is written over it.
    public private(set) var loadError: Error?

    // Set when the last save or delete couldn't write the file.
    public private(set) var lastError: Error?

    // MARK: - Lifecycle

    // One JSON file per type, named after the type unless fileName is given.
    public init(destination: Destination = .local(.applicationSupportDirectory), fileName: String? = nil) {
        storage = Storage(destination: destination, fileName: "\(fileName ?? "\(T.self)").json")
        load()
    }

    init(storage: Storage) {
        self.storage = storage
        load()
    }

    // MARK: - Reading

    public func fetchAll() -> Set<T> {
        collection
    }

    public func fetch(id: String) -> T? {
        collection.first { $0.id == id }
    }

    // MARK: - Writing

    // Adds the item, or replaces the one with the same id.
    open func save(_ item: T) {
        collection.update(with: item)
        persist()
    }

    open func save(_ items: Set<T>) {
        items.forEach { collection.update(with: $0) }
        persist()
    }

    open func delete(_ item: T) {
        collection.remove(item)
        persist()
    }

    open func delete(_ items: Set<T>) {
        collection.subtract(items)
        persist()
    }

    // MARK: - Deletion

    // Deletes the file and empties the collection.
    open func removeFile() throws {
        try storage.remove()
        collection = []
        loadError = nil
        lastError = nil
    }

    // MARK: - Private

    private func load() {
        do {
            collection = Set(try storage.read([T].self) ?? [])
        } catch {
            loadError = error
        }
    }

    private func persist() {
        do {
            guard loadError == nil else { throw StorageError.writeBlockedWhileLoadFailed }
            try storage.write(Array(collection))
            lastError = nil
        } catch {
            lastError = error
        }
    }
}
