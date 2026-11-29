import Foundation

open class Service<T: Storable> {

    // MARK: - Properties

    private let persistence: Persistence
    private let configuration: ServiceConfiguration
    private static var logCategory: String { "\(T.self)" }

    private var store = CollectionStore<T>()
    private let stateLock = NSLock()

    private var coalesceWorkItem: DispatchWorkItem?
    private let persistQueue = DispatchQueue(label: "com.snappsengineering.snappystorage.persist")
    private let initialLoadQueue = DispatchQueue(label: "com.snappsengineering.snappystorage.initialLoad")

    public var collection: Set<T> {
        loadIfNeeded()
        return withLocked { $0.collection! }
    }

    public var loadError: Error? { withLocked { $0.loadError } }

    public var lastError: Error? { withLocked { $0.lastError } }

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
    }

    internal init(persistence: Persistence, configuration: ServiceConfiguration = ServiceConfiguration()) {
        self.configuration = configuration
        self.persistence = persistence
    }

    // MARK: - Collection

    public var count: Int {
        loadIfNeeded()
        return withLocked { $0.index.count }
    }

    public var loadState: CollectionLoadState {
        withLocked { $0.loadState }
    }

    public func preload() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            loadIfNeeded()
        }
    }

    @discardableResult
    public func load() async -> CollectionLoadState {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                loadIfNeeded()
                continuation.resume(returning: loadState)
            }
        }
    }

    public func fetchAll() -> Set<T> {
        collection
    }

    public func fetch(id: String) -> T? {
        loadIfNeeded()
        return withLocked { $0.index[id] }
    }

    open func save(_ item: T) {
        guard mutate({ $0.save(item) }) else { return }
        schedulePersist()
    }

    open func save(_ items: Set<T>) {
        guard mutate({ $0.save(items) }) else { return }
        schedulePersist()
    }

    open func delete(_ item: T) {
        guard mutate({ $0.delete(item) }) else { return }
        schedulePersist()
    }

    open func delete(_ items: Set<T>) {
        guard mutate({ $0.delete(items) }) else { return }
        schedulePersist()
    }

    open func replace(_ items: Set<T>) {
        guard mutate({ $0.replace(items) }) else { return }
        schedulePersist()
    }

    open func batch(_ changes: (inout Set<T>) -> Void) {
        guard mutate({ $0.batch(changes) }) else { return }
        schedulePersist()
    }

    open func setExactlyOne(_ item: T?) {
        batch { items in
            items = item.map { Set([$0]) } ?? []
        }
    }

    /// Same as `save(_:)`; kept for API compatibility.
    open func setDefaultItem(_ item: T) {
        save(item)
    }

    // MARK: - Persistence

    public func flush() {
        cancelCoalescedPersist()
        guard withLocked({ $0.isLoaded }) else { return }
        let shouldNotify = persistQueue.sync { runPersistBody() }
        if shouldNotify {
            collectionDidChange()
        }
    }

    public func backupFile(suffix: String = "bak") throws -> URL? {
        try persistence.createBackup(suffix: suffix)
    }

    public func persistThrowing() throws {
        flush()
        guard let lastError = withLocked({ $0.lastError }) else { return }
        throw lastError
    }

    func persist() {
        schedulePersist()
    }

    /// Called after in-memory collection changes, successful persist, or persist failure (`lastError`).
    open func collectionDidChange() {}

    // MARK: - Loading

    public func removeFile() throws {
        try persistence.remove()
        cancelCoalescedPersist()
        withLockedMutating { $0.afterRemoveFile() }
        collectionDidChange()
    }

    public func reload() {
        cancelCoalescedPersist()
        withLockedMutating { $0.reload(from: persistence, typeName: Self.logCategory) }
        collectionDidChange()
    }

    public func unload() {
        cancelCoalescedPersist()
        withLockedMutating { $0.unload() }
        collectionDidChange()
    }

    // MARK: - Private

    @discardableResult
    private func mutate(_ body: (inout CollectionStore<T>) -> Bool) -> Bool {
        loadIfNeeded()
        return withLockedMutating(body)
    }

    private func withLocked<R>(_ body: (CollectionStore<T>) -> R) -> R {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body(store)
    }

    @discardableResult
    private func withLockedMutating<R>(_ body: (inout CollectionStore<T>) -> R) -> R {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body(&store)
    }

    private func loadIfNeeded() {
        stateLock.lock()
        if store.isLoaded {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        var didInitialLoad = false
        initialLoadQueue.sync {
            stateLock.lock()
            if store.isLoaded {
                stateLock.unlock()
                return
            }
            stateLock.unlock()

            let loaded = CollectionStore<T>.load(from: persistence, typeName: Self.logCategory)

            stateLock.lock()
            didInitialLoad = store.adoptInitialLoad(loaded)
            stateLock.unlock()
        }
        if didInitialLoad {
            collectionDidChange()
        }
    }

    private func schedulePersist() {
        guard let delay = CollectionStore<T>.coalesceDelay(interval: configuration.persistCoalesceInterval) else {
            let shouldNotify = persistQueue.sync { runPersistBody() }
            if shouldNotify {
                collectionDidChange()
            }
            return
        }
        stateLock.lock()
        coalesceWorkItem?.cancel()
        var work: DispatchWorkItem!
        work = DispatchWorkItem { [weak self] in
            guard let self, !work.isCancelled else { return }
            let shouldNotify = self.runPersistBody()
            guard shouldNotify else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                self.collectionDidChange()
            }
        }
        coalesceWorkItem = work
        stateLock.unlock()
        persistQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @discardableResult
    private func runPersistBody() -> Bool {
        let request = withLockedMutating { $0.prepareDiskWrite(logCategory: Self.logCategory) }

        switch request {
        case .skippedLoadError:
            return false
        case .write(let payload):
            let writeError: Error?
            do {
                try persistence.write(payload)
                writeError = nil
            } catch {
                writeError = error
            }
            _ = withLockedMutating { $0.completeDiskWrite(error: writeError, logCategory: Self.logCategory) }
            return true
        }
    }

    private func cancelCoalescedPersist() {
        stateLock.lock()
        coalesceWorkItem?.cancel()
        coalesceWorkItem = nil
        stateLock.unlock()
    }
}
