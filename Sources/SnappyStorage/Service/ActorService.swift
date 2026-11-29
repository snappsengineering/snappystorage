import Foundation

public actor ActorService<T: Storable & Sendable> {

    // MARK: - Properties

    private let persistence: Persistence
    private let configuration: ServiceConfiguration
    private static var logCategory: String { "\(T.self)" }

    private var store = CollectionStore<T>()
    private let continuation: AsyncStream<Set<T>>.Continuation

    private var coalesceTask: Task<Void, Never>?

    public var loadError: Error? { store.loadError }

    public var lastError: Error? { store.lastError }

    public nonisolated let updates: AsyncStream<Set<T>>

    // MARK: - Lifecycle

    public init(
        destination: Destination = .local(.applicationSupportDirectory),
        fileName: String? = nil,
        fileExtension: String = "json",
        jsonEncoder: JSONEncoder = JSONEncoder(),
        jsonDecoder: JSONDecoder = JSONDecoder(),
        encryption: Encryption? = nil,
        configuration: ServiceConfiguration = ServiceConfiguration()
    ) {
        self.configuration = configuration
        self.persistence = Persistence(
            destination: destination,
            fileName: fileName ?? "\(T.self)",
            fileExtension: fileExtension,
            encoder: jsonEncoder,
            decoder: jsonDecoder,
            encryption: encryption
        )
        let (stream, continuation) = AsyncStream<Set<T>>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.updates = stream
        self.continuation = continuation
        continuation.yield([])
    }

    deinit {
        continuation.finish()
    }

    // MARK: - Collection

    public var loadState: CollectionLoadState {
        store.loadState
    }

    @discardableResult
    public func load() -> CollectionLoadState {
        loadIfNeeded()
        return loadState
    }

    public func preload() {
        loadIfNeeded()
    }

    public func fetchAll() -> Set<T> {
        loadIfNeeded()
        return store.collection!
    }

    public func fetch(id: String) -> T? {
        loadIfNeeded()
        return store.index[id]
    }

    public var count: Int {
        loadIfNeeded()
        return store.index.count
    }

    public func save(_ item: T) {
        guard mutate({ $0.save(item) }) else { return }
        schedulePersist()
    }

    public func save(_ items: Set<T>) {
        guard mutate({ $0.save(items) }) else { return }
        schedulePersist()
    }

    public func delete(_ item: T) {
        guard mutate({ $0.delete(item) }) else { return }
        schedulePersist()
    }

    public func delete(_ items: Set<T>) {
        guard mutate({ $0.delete(items) }) else { return }
        schedulePersist()
    }

    public func replace(_ items: Set<T>) {
        guard mutate({ $0.replace(items) }) else { return }
        schedulePersist()
    }

    public func batch(_ changes: (inout Set<T>) -> Void) {
        guard mutate({ $0.batch(changes) }) else { return }
        schedulePersist()
    }

    public func setExactlyOne(_ item: T?) {
        batch { items in
            items = item.map { Set([$0]) } ?? []
        }
    }

    /// Same as `save(_:)`; kept for API compatibility.
    public func setDefaultItem(_ item: T) {
        save(item)
    }

    // MARK: - Persistence

    public func flush() {
        coalesceTask?.cancel()
        coalesceTask = nil
        guard store.isLoaded else { return }
        performPersist()
    }

    public func backupFile(suffix: String = "bak") throws -> URL? {
        try persistence.createBackup(suffix: suffix)
    }

    public func persistThrowing() throws {
        flush()
        guard let lastError = store.lastError else { return }
        throw lastError
    }

    // MARK: - Loading

    public func removeFile() throws {
        try persistence.remove()
        coalesceTask?.cancel()
        coalesceTask = nil
        store.afterRemoveFile()
        continuation.yield([])
    }

    public func reload() {
        coalesceTask?.cancel()
        coalesceTask = nil
        store.reload(from: persistence, typeName: Self.logCategory)
        continuation.yield(store.collection!)
    }

    public func unload() {
        coalesceTask?.cancel()
        coalesceTask = nil
        store.unload()
        continuation.yield([])
    }

    // MARK: - Private

    @discardableResult
    private func mutate(_ body: (inout CollectionStore<T>) -> Bool) -> Bool {
        loadIfNeeded()
        return body(&store)
    }

    private func loadIfNeeded() {
        guard !store.isLoaded else { return }
        let loaded = CollectionStore<T>.load(from: persistence, typeName: Self.logCategory)
        _ = store.adoptInitialLoad(loaded)
        continuation.yield(store.collection!)
    }

    private func schedulePersist() {
        if let delay = CollectionStore<T>.coalesceDelay(interval: configuration.persistCoalesceInterval) {
            coalesceTask?.cancel()
            coalesceTask = Task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                performPersist()
            }
        } else {
            performPersist()
        }
    }

    func persist() {
        schedulePersist()
    }

    private func performPersist() {
        let outcome = store.writeToDisk(persistence: persistence, logCategory: Self.logCategory)
        guard case .finished(let snapshot) = outcome else { return }
        continuation.yield(snapshot)
    }
}
