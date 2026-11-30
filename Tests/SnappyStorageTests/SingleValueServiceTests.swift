import XCTest
@testable import SnappyStorage

final class SingleValueServiceTests: XCTestCase {

    // MARK: - Properties

    private var tempDir: URL!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnappySVSTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testSaveAndLoad() throws {
        struct AppConfig: Codable, Equatable { var name: String; var version: String }
        let svc = SingleValueService<AppConfig>(
            destination: .custom(tempDir.path),
            fileName: "AppConfig"
        )
        let config = AppConfig(name: "Alice", version: "1.0")
        try svc.save(config)
        let loaded = try svc.load()
        XCTAssertEqual(loaded, config)
        XCTAssertEqual(svc.lastLoadState, .present)
        XCTAssertNil(svc.loadError)
    }

    func testLoadReturnsNilWhenMissing() throws {
        let svc = SingleValueService<String>(
            destination: .custom(tempDir.path),
            fileName: "empty"
        )
        XCTAssertNil(try svc.load())
        XCTAssertEqual(svc.lastLoadState, .missing)
        XCTAssertNil(svc.loadError)
    }

    func testRemove() throws {
        let svc = SingleValueService<Bool>(
            destination: .custom(tempDir.path),
            fileName: "flag"
        )
        try svc.save(true)
        try svc.remove()
        XCTAssertNil(try svc.load())
        XCTAssertEqual(svc.lastLoadState, .missing)
    }

    func testEncryptedSingleValue() throws {
        let enc = Encryption(key: Encryption.generateKey())
        let svc = SingleValueService<String>(
            destination: .custom(tempDir.path),
            fileName: "secret",
            encryption: enc
        )
        try svc.save("classified")
        XCTAssertEqual(try svc.load(), "classified")
    }

    func testBackupFileCreatesSibling() throws {
        struct AppConfig: Codable { var theme: String }
        let svc = SingleValueService<AppConfig>(destination: .custom(tempDir.path), fileName: "cfg")
        try svc.save(AppConfig(theme: "dark"))
        let backup = try XCTUnwrap(svc.backupFile())
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }

    func testLoadThrowsOnCorruptDataAndSetsLoadError() throws {
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "corrupt")))
        try storage.write(Data("not json".utf8))
        let svc = SingleValueService<String>(destination: .custom(tempDir.path), fileName: "corrupt")
        XCTAssertThrowsError(try svc.load())
        XCTAssertEqual(svc.lastLoadState, .failed)
        XCTAssertNotNil(svc.loadError)
        XCTAssertNotNil(svc.lastError)
        XCTAssertEqual(svc.loadError?.localizedDescription, svc.lastError?.localizedDescription)
    }

    func testSaveBlockedAfterFailedLoad() throws {
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "blocked")))
        let original = Data("not json".utf8)
        try storage.write(original)
        let svc = SingleValueService<String>(destination: .custom(tempDir.path), fileName: "blocked")
        XCTAssertThrowsError(try svc.load())
        XCTAssertThrowsError(try svc.save("overwrite")) { error in
            guard case StorageError.writeBlockedWhileLoadFailed = error else {
                return XCTFail("Expected writeBlockedWhileLoadFailed, got \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: tempDir.appendingPathComponent("blocked.json")), original)
    }

    func testPlaintextJSONLoadsWhenEncryptionEnabled() throws {
        struct Pref: Codable, Equatable { var theme: String }
        let plainURL = tempDir.appendingPathComponent("plain.json")
        try Data(#"{"theme":"light"}"#.utf8).write(to: plainURL)
        let svc = SingleValueService<Pref>(
            destination: .custom(tempDir.path),
            fileName: "plain",
            encryption: Encryption(keyString: "com.snapps.schmoozy")
        )
        XCTAssertEqual(try svc.load(), Pref(theme: "light"))
        XCTAssertEqual(svc.lastLoadState, .present)
    }
}
