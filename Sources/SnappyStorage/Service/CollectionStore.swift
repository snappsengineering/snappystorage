import Foundation

/// Shared in-memory collection state, load handling, write guard, and disk persist for collection services.
internal struct CollectionStore<T: Storable> {

    // MARK: - Properties

    private(set) var collection: Set<T>?
    private(set) var index: [String: T] = [:]
    var loadError: Error?
    var lastError: Error?

    // MARK: - Loading

    struct Loaded {
        let collection: Set<T>
        let index: [String: T]
        let loadError: Error?
    }

    var loadState: CollectionLoadState {
        guard let collection else { return .notLoaded }
        if loadError != nil { return .failed }
        return collection.isEmpty ? .empty : .loaded(count: collection.count)
    }

    var isLoaded: Bool { collection != nil }

    static func load(from persistence: Persistence, typeName: String) -> Loaded {
        do {
            let items = try persistence.readCollection(T.self)
            let collection = CollectionBacking.normalizedCollection(items, logCategory: typeName)
            return Loaded(
                collection: collection,
                index: CollectionBacking.idIndex(items),
                loadError: nil
            )
        } catch StorageError.fileDoesNotExist {
            return Loaded(collection: [], index: [:], loadError: nil)
        } catch {
            StorageLog.warning(
                "SnappyStorage failed to load collection, starting empty: \(error.localizedDescription)",
                category: typeName
            )
            return Loaded(collection: [], index: [:], loadError: error)
        }
    }

    mutating func adoptInitialLoad(_ loaded: Loaded) -> Bool {
        guard collection == nil else { return false }
        apply(loaded)
        return true
    }

    mutating func apply(_ loaded: Loaded) {
        collection = loaded.collection
        index = loaded.index
        loadError = loaded.loadError
    }

    mutating func reload(from persistence: Persistence, typeName: String) {
        let loaded = Self.load(from: persistence, typeName: typeName)
        collection = loaded.collection
        loadError = loaded.loadError
        lastError = nil
        index = loaded.index
    }

    mutating func afterRemoveFile() {
        collection = []
        index = [:]
        loadError = nil
        lastError = nil
    }

    mutating func unload() {
        collection = nil
        index = [:]
        loadError = nil
    }

    // MARK: - Collection

    @discardableResult
    mutating func save(_ item: T) -> Bool {
        mutateIfWritable { collection, index in
            collection.upsert(item)
            index[item.id] = item
        }
    }

    @discardableResult
    mutating func save(_ items: Set<T>) -> Bool {
        mutateIfWritable { collection, index in
            items.forEach {
                collection.upsert($0)
                index[$0.id] = $0
            }
        }
    }

    @discardableResult
    mutating func delete(_ item: T) -> Bool {
        mutateIfWritable { collection, index in
            collection.remove(item)
            index.removeValue(forKey: item.id)
        }
    }

    @discardableResult
    mutating func delete(_ items: Set<T>) -> Bool {
        mutateIfWritable { collection, index in
            items.forEach {
                collection.remove($0)
                index.removeValue(forKey: $0.id)
            }
        }
    }

    @discardableResult
    mutating func replace(_ items: Set<T>) -> Bool {
        guard prepareWrite() else { return false }
        collection = items
        index = CollectionBacking.idIndex(items)
        return true
    }

    @discardableResult
    mutating func batch(_ changes: (inout Set<T>) -> Void) -> Bool {
        guard prepareWrite() else { return false }
        var updated = collection!
        changes(&updated)
        collection = updated
        index = CollectionBacking.idIndex(updated)
        return true
    }

    // MARK: - Persistence

    enum PersistOutcome {
        case skippedLoadError
        case finished(snapshot: Set<T>)
    }

    enum PersistWriteRequest {
        case skippedLoadError
        case write([T])
    }

    /// `nil` means persist immediately; otherwise schedule after this delay.
    static func coalesceDelay(interval: TimeInterval?) -> TimeInterval? {
        guard let interval, interval > 0 else { return nil }
        return interval
    }

    mutating func prepareDiskWrite(logCategory: String) -> PersistWriteRequest {
        if let loadError {
            lastError = loadError
            StorageLog.warning(
                "Skipping persist because the backing file failed to load; on-disk data preserved",
                category: logCategory
            )
            return .skippedLoadError
        }
        return .write(Array(collection ?? []))
    }

    mutating func completeDiskWrite(error: Error?, logCategory: String) -> PersistOutcome {
        if let error {
            lastError = error
            StorageLog.warning(
                "SnappyStorage persist failed: \(error.localizedDescription)",
                category: logCategory
            )
        } else {
            lastError = nil
        }
        let snapshot = collection ?? []
        return .finished(snapshot: snapshot)
    }

    mutating func writeToDisk(persistence: Persistence, logCategory: String) -> PersistOutcome {
        switch prepareDiskWrite(logCategory: logCategory) {
        case .skippedLoadError:
            return .skippedLoadError
        case .write(let payload):
            let writeError: Error?
            do {
                try persistence.write(payload)
                writeError = nil
            } catch {
                writeError = error
            }
            return completeDiskWrite(error: writeError, logCategory: logCategory)
        }
    }

    // MARK: - Private

    private mutating func prepareWrite() -> Bool {
        guard loadError == nil else {
            lastError = loadError
            return false
        }
        return collection != nil
    }

    private mutating func mutateIfWritable(
        _ body: (inout Set<T>, inout [String: T]) -> Void
    ) -> Bool {
        guard prepareWrite() else { return false }
        var col = collection!
        var idx = index
        body(&col, &idx)
        collection = col
        index = idx
        return true
    }
}
