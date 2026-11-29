import XCTest
@testable import SnappyStorage

final class LoadSingleFlightTests: XCTestCase {

    // MARK: - Properties

    private var tempDir: URL!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnappySingleFlight-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func probeService() -> (Service<StoredObject>, Probe) {
        let probe = Probe()
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        persistence.readCollectionProbe = { probe.reads += 1 }
        return (Service(persistence: persistence), probe)
    }

    func testConcurrentFirstLoadHitsDiskOnce() {
        let writer = Service<StoredObject>(destination: .custom(tempDir.path))
        writer.save(StoredObject(name: "only", value: 1))
        writer.flush()
        writer.unload()

        let (service, probe) = probeService()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "concurrent-load", attributes: .concurrent)
        for _ in 0..<32 {
            group.enter()
            queue.async {
                _ = service.fetchAll()
                group.leave()
            }
        }
        group.wait()

        XCTAssertEqual(probe.reads, 1)
        XCTAssertEqual(service.count, 1)
    }

    func testPreloadAndMainThreadReadShareSingleDiskLoad() async {
        let writer = Service<StoredObject>(destination: .custom(tempDir.path))
        writer.save(StoredObject(name: "warm", value: 3))
        writer.flush()
        writer.unload()

        let (service, probe) = probeService()
        service.preload()
        try? await Task.sleep(for: .milliseconds(80))
        _ = service.fetchAll()

        XCTAssertEqual(probe.reads, 1)
        XCTAssertEqual(service.count, 1)
    }

    private final class Probe: @unchecked Sendable {
        var reads = 0
    }
}
