import XCTest
@testable import SnappyStorage

#if canImport(Combine)
import Combine
#endif

final class LoadFailureRecoveryTests: XCTestCase {

    // MARK: - Properties

    private var tempDir: URL!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnappyLoadFailure-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func corruptOnDisk(bytes: Data = Data("unreadable".utf8)) throws {
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        try storage.write(bytes)
    }

    func testLoadFailureLoadStateAndErrorsAreSet() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        XCTAssertEqual(service.loadState, .failed)
        XCTAssertNotNil(service.loadError)
    }

    func testBlockedSaveCopiesLoadErrorIntoLastError() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        service.save(StoredObject(name: "nope", value: 1))
        XCTAssertEqual(service.lastError?.localizedDescription, service.loadError?.localizedDescription)
    }

    func testBlockedWriteVariantsSetLastError() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        let item = StoredObject(name: "blocked", value: 1)
        service.save(Set([item]))
        service.delete(item)
        service.delete(Set([item]))
        service.batch { $0.insert(item) }
        XCTAssertEqual(service.lastError?.localizedDescription, service.loadError?.localizedDescription)
    }

    func testBlockedReplaceDoesNotOverwriteCorruptFile() throws {
        let corrupt = Data("corrupt".utf8)
        try corruptOnDisk(bytes: corrupt)
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        service.replace([StoredObject(name: "new", value: 99)])
        service.flush()
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        XCTAssertEqual(try storage.read(), corrupt)
    }

    func testPersistThrowingSurfacesBlockedLoadError() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        service.save(StoredObject(name: "nope", value: 1))
        XCTAssertNotNil(service.lastError)
        XCTAssertThrowsError(try service.persistThrowing()) { error in
            XCTAssertEqual((error as NSError).localizedDescription, (service.lastError as NSError?)?.localizedDescription)
        }
    }

    func testReloadExitAfterRepair() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        XCTAssertNotNil(service.loadError)

        let good = Data(#"[{"id":"1","name":"ok","value":0}]"#.utf8)
        try Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject"))).write(good)
        service.reload()
        XCTAssertNil(service.loadError)
        XCTAssertEqual(service.loadState, .loaded(count: 1))
        service.save(StoredObject(name: "after", value: 2))
        service.flush()
        let reloaded = Service<StoredObject>(destination: .custom(tempDir.path))
        XCTAssertEqual(reloaded.count, 2)
    }

    func testRemoveFileExitStartsFresh() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        try service.removeFile()
        XCTAssertNil(service.loadError)
        XCTAssertEqual(service.loadState, .empty)
        service.save(StoredObject(name: "fresh", value: 1))
        service.flush()
        XCTAssertEqual(Service<StoredObject>(destination: .custom(tempDir.path)).count, 1)
    }

    func testPermanentlyUnreadableFileIsNotSilentDeadEnd() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        for _ in 0..<3 {
            service.save(StoredObject(name: "still-blocked", value: 0))
        }
        XCTAssertNotNil(service.loadError)
        XCTAssertNotNil(service.lastError)
        try service.removeFile()
        XCTAssertNil(service.loadError)
        service.save(StoredObject(name: "recovered", value: 1))
        service.flush()
        XCTAssertEqual(service.count, 1)
    }

    func testUnloadCancelsCoalescedPersistAfterLoadFailure() async throws {
        let corrupt = Data("corrupt".utf8)
        try corruptOnDisk(bytes: corrupt)
        let config = ServiceConfiguration(persistCoalesceInterval: 0.2)
        let service = Service<StoredObject>(destination: .custom(tempDir.path), configuration: config)
        _ = service.fetchAll()
        service.save(StoredObject(name: "blocked", value: 1))
        service.unload()
        try await Task.sleep(for: .milliseconds(350))
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        XCTAssertEqual(try storage.read(), corrupt)
    }

    func testActorBlockedWriteSetsLastError() async throws {
        try corruptOnDisk()
        let svc = ActorService<StoredObject>(destination: .custom(tempDir.path))
        _ = await svc.fetchAll()
        await svc.save(StoredObject(name: "nope", value: 1))
        let lastError = await svc.lastError
        let loadError = await svc.loadError
        XCTAssertEqual(lastError?.localizedDescription, loadError?.localizedDescription)
    }

    func testActorBlockedWriteVariantsSetLastError() async throws {
        try corruptOnDisk()
        let svc = ActorService<StoredObject>(destination: .custom(tempDir.path))
        _ = await svc.fetchAll()
        let item = StoredObject(name: "nope", value: 1)
        await svc.save(Set([item]))
        await svc.delete(item)
        await svc.delete(Set([item]))
        await svc.batch { $0.insert(item) }
        let lastError = await svc.lastError
        let loadError = await svc.loadError
        XCTAssertEqual(lastError?.localizedDescription, loadError?.localizedDescription)
    }

    func testActorRemoveFileAndReloadExits() async throws {
        try corruptOnDisk()
        let svc = ActorService<StoredObject>(destination: .custom(tempDir.path))
        _ = await svc.fetchAll()
        try await svc.removeFile()
        var loadError = await svc.loadError
        XCTAssertNil(loadError)
        await svc.save(StoredObject(name: "ok", value: 1))
        await svc.flush()

        try corruptOnDisk()
        await svc.reload()
        loadError = await svc.loadError
        XCTAssertNotNil(loadError)
        let good = Data(#"[{"id":"1","name":"fixed","value":0}]"#.utf8)
        try Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject"))).write(good)
        await svc.reload()
        loadError = await svc.loadError
        XCTAssertNil(loadError)
    }

    func testBlockedSaveLeavesCollectionEmpty() throws {
        try corruptOnDisk()
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        XCTAssertTrue(service.fetchAll().isEmpty)
        service.save(StoredObject(name: "blocked", value: 1))
        XCTAssertTrue(service.fetchAll().isEmpty)
        XCTAssertNotNil(service.loadError)
        XCTAssertNotNil(service.lastError)
    }

    #if canImport(Combine)
    func testPublishedServiceDoesNotNotifyOnBlockedWrite() throws {
        try corruptOnDisk()
        let service = PublishedService<StoredObject>(destination: .custom(tempDir.path))
        var changeCount = 0
        let cancellable = service.objectWillChange.sink { changeCount += 1 }
        defer { cancellable.cancel() }
        _ = service.fetchAll()
        let before = changeCount
        service.save(StoredObject(name: "blocked", value: 1))
        XCTAssertEqual(changeCount, before)
        XCTAssertNotNil(service.loadError)
        XCTAssertNotNil(service.lastError)
    }
    #endif
}
