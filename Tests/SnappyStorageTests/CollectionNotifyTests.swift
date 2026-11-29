import XCTest
@testable import SnappyStorage
#if canImport(Combine)
import Combine
#endif

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }
    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class LockedLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }
    func removeAll() {
        lock.lock()
        lines = []
        lock.unlock()
    }
    var snapshot: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

final class CollectionNotifyTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnappyNotify-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func makePersistence(
        configuration: ServiceConfiguration = ServiceConfiguration(),
        onWrite: (() -> Void)? = nil
    ) -> (Service<StoredObject>, ServiceConfiguration) {
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        persistence.onWriteProbe = onWrite
        let service = Service<StoredObject>(persistence: persistence, configuration: configuration)
        return (service, configuration)
    }

    func testImmediateSaveNotifiesAfterDiskWriteOnCaller() {
        let log = LockedLog()
        final class OrderService: Service<StoredObject> {
            let sink: (String) -> Void
            init(persistence: Persistence, sink: @escaping (String) -> Void) {
                self.sink = sink
                super.init(persistence: persistence)
            }
            override func collectionDidChange() { sink("notify") }
        }
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        persistence.onWriteProbe = { log.append("write") }
        let service = OrderService(persistence: persistence) { log.append($0) }
        _ = service.fetchAll()
        log.removeAll()
        service.save(StoredObject(name: "a", value: 1))
        XCTAssertEqual(log.snapshot, ["write", "notify"])
    }

    func testFlushNotifiesOnceAfterWrite() {
        let writeCount = LockedCounter()
        final class CountService: Service<StoredObject> {
            var notifyCount = 0
            override func collectionDidChange() { notifyCount += 1 }
        }
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        persistence.onWriteProbe = { writeCount.increment() }
        let service = CountService(persistence: persistence)
        _ = service.fetchAll()
        service.save(StoredObject(name: "a", value: 1))
        let notifyBeforeFlush = service.notifyCount
        service.flush()
        XCTAssertEqual(writeCount.current, 2)
        XCTAssertEqual(service.notifyCount, notifyBeforeFlush + 1)
    }

    func testCoalescedPersistSingleWriteAndSingleNotify() {
        let writeCount = LockedCounter()
        final class CountService: Service<StoredObject> {
            var notifyCount = 0
            override func collectionDidChange() { notifyCount += 1 }
        }
        let config = ServiceConfiguration(persistCoalesceInterval: 0.05)
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        persistence.onWriteProbe = { writeCount.increment() }
        let service = CountService(persistence: persistence, configuration: config)
        let exp = expectation(description: "coalesced")
        _ = service.fetchAll()
        let notifyAfterLoad = service.notifyCount
        service.save(StoredObject(name: "a", value: 1))
        service.save(StoredObject(name: "b", value: 2))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            XCTAssertEqual(writeCount.current, 1)
            XCTAssertEqual(service.notifyCount, notifyAfterLoad + 1)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 2)
    }

    func testCancelledCoalescedDoesNotNotify() {
        final class CountService: Service<StoredObject> {
            var notifyCount = 0
            override func collectionDidChange() { notifyCount += 1 }
        }
        let config = ServiceConfiguration(persistCoalesceInterval: 2)
        let service = CountService(
            destination: .custom(tempDir.path),
            configuration: config
        )
        _ = service.fetchAll()
        service.save(StoredObject(name: "a", value: 1))
        let beforeFlush = service.notifyCount
        service.flush()
        XCTAssertEqual(service.notifyCount, beforeFlush + 1)
    }

    func testLoadBlockedWriteDoesNotNotify() throws {
        final class CountService: Service<StoredObject> {
            var notifyCount = 0
            override func collectionDidChange() { notifyCount += 1 }
        }
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        try storage.write(Data("corrupt".utf8))
        let service = CountService(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        let afterLoad = service.notifyCount
        service.save(StoredObject(name: "a", value: 1))
        XCTAssertNotNil(service.loadError)
        XCTAssertEqual(service.notifyCount, afterLoad)
    }

    func testSaveFromNotifyHookDoesNotDeadlock() {
        final class FlushOnNotifyService: Service<StoredObject> {
            var reentered = false
            override func collectionDidChange() {
                guard !reentered else { return }
                reentered = true
                flush()
            }
        }
        let service = FlushOnNotifyService(destination: .custom(tempDir.path))
        let exp = expectation(description: "done")
        DispatchQueue.global().async {
            service.save(StoredObject(name: "a", value: 1))
            exp.fulfill()
        }
        wait(for: [exp], timeout: 2)
        XCTAssertTrue(service.reentered)
    }

    #if canImport(Combine)
    func testPublishedServiceAppliesOnMainThread() {
        let service = PublishedService<StoredObject>(destination: .custom(tempDir.path))
        let exp = expectation(description: "main")
        DispatchQueue.global(qos: .userInitiated).async {
            service.save(StoredObject(name: "a", value: 1))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertEqual(service.published.count, 1)
                exp.fulfill()
            }
        }
        wait(for: [exp], timeout: 2)
    }
    #endif

    func testInitialLoadNotifiesAfterLoadQueueReturns() {
        let phases = LockedLog()
        final class LoadOrderService: Service<StoredObject> {
            let sink: (String) -> Void
            init(destination: Destination, sink: @escaping (String) -> Void) {
                self.sink = sink
                super.init(destination: destination)
            }
            override func collectionDidChange() { sink("notify") }
        }
        let seed = Service<StoredObject>(destination: .custom(tempDir.path))
        seed.save(StoredObject(name: "seed", value: 1))
        seed.flush()
        seed.unload()

        let service = LoadOrderService(destination: .custom(tempDir.path)) { phases.append($0) }
        phases.append("afterInit")
        _ = service.fetchAll()
        XCTAssertEqual(phases.snapshot, ["afterInit", "notify"])
    }

    func testRemoveFileNotifiesOnCaller() throws {
        final class CountService: Service<StoredObject> {
            var notifyCount = 0
            override func collectionDidChange() { notifyCount += 1 }
        }
        let service = CountService(destination: .custom(tempDir.path))
        service.save(StoredObject(name: "a", value: 1))
        let before = service.notifyCount
        try service.removeFile()
        XCTAssertEqual(service.notifyCount, before + 1)
        XCTAssertTrue(service.fetchAll().isEmpty)
    }
}
