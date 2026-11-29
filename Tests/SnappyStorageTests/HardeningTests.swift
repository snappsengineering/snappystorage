import XCTest
@testable import SnappyStorage

#if canImport(Combine)
import Combine
#endif
#if canImport(Security)
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
import Security
#endif

final class HardeningTests: XCTestCase {

    // MARK: - Properties

    private var tempDir: URL!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnappyHardening-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testRemoveFileClearsInMemoryCollection() throws {
        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        service.save(StoredObject(name: "gone", value: 1))
        try service.removeFile()
        XCTAssertTrue(service.fetchAll().isEmpty)
        service.save(StoredObject(name: "fresh", value: 2))
        let reloaded = Service<StoredObject>(destination: .custom(tempDir.path))
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.fetchAll().first?.name, "fresh")
    }

    func testReloadAfterRepairAllowsWrites() throws {
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        try storage.write(Data("not-json".utf8))

        let service = Service<StoredObject>(destination: .custom(tempDir.path))
        _ = service.fetchAll()
        service.save(StoredObject(name: "blocked", value: 1))
        service.flush()
        XCTAssertEqual(try storage.read(), Data("not-json".utf8))

        let good = Data(#"[{"id":"1","name":"fixed","value":0}]"#.utf8)
        try storage.write(good)
        service.reload()
        XCTAssertNil(service.loadError)
        service.save(StoredObject(name: "after-reload", value: 2))
        service.flush()
        let reloaded = Service<StoredObject>(destination: .custom(tempDir.path))
        XCTAssertEqual(reloaded.count, 2)
    }

    func testBlobServiceRejectsInvalidFileName() {
        XCTAssertThrowsError(
            try BlobService(destination: .custom(tempDir.path), fileName: "../blob", fileExtension: "dat")
                .storeData(Data("x".utf8))
        )
    }

    func testInvalidFileNameRejected() {
        XCTAssertThrowsError(
            try Location(
                destination: .custom(tempDir.path),
                file: File(name: "../escape")
            ).fileURL()
        )
        XCTAssertThrowsError(
            try Location(
                destination: .custom(tempDir.path),
                file: File(name: "bad/name")
            ).fileURL()
        )
    }

    func testModelWithAddedOptionalFieldDecodesLegacyJSON() throws {
        let legacy = #"{"id":"1","name":"legacy"}"#
        try Data(#"[{"id":"1","name":"legacy"}]"#.utf8).write(
            to: tempDir.appendingPathComponent("LegacyNote.json")
        )
        struct LegacyNote: Storable {
            var id: String
            var name: String
            var color: String?
        }
        let service = Service<LegacyNote>(destination: .custom(tempDir.path), fileName: "LegacyNote")
        XCTAssertEqual(service.fetch(id: "1")?.color, nil)
        XCTAssertEqual(service.fetch(id: "1")?.name, "legacy")
        _ = legacy // documents single-record shape
    }

    func testDuplicateIdsCollapseLastWinsAndLogDropCount() throws {
        var warnings: [String] = []
        StorageLog.warningProbe = { message, _ in warnings.append(message) }
        defer { StorageLog.warningProbe = nil }

        let duplicateID = "duplicate-id"
        var persistence = Persistence(
            destination: .custom(tempDir.path),
            fileName: "StoredObject",
            fileExtension: "json",
            encoder: JSONEncoder(),
            decoder: JSONDecoder(),
            encryption: nil
        )
        try persistence.write([
            StoredObject(id: duplicateID, name: "first", value: 1),
            StoredObject(id: duplicateID, name: "last", value: 2),
            StoredObject(id: "unique", name: "solo", value: 3),
        ])

        let service = Service<StoredObject>(persistence: persistence)
        XCTAssertEqual(service.count, 2)
        XCTAssertEqual(service.fetch(id: duplicateID)?.value, 2)
        XCTAssertEqual(warnings, ["Dropped 1 duplicate id(s) while loading collection"])
    }

    #if canImport(Combine)
    func testReloadUpdatesPublishedService() throws {
        let storage = Storage(location: Location(destination: .custom(tempDir.path), file: File(name: "StoredObject")))
        let service = PublishedService<StoredObject>(destination: .custom(tempDir.path))
        service.save(StoredObject(name: "first", value: 1))
        XCTAssertEqual(service.published.count, 1)

        let replacement = StoredObject(name: "disk-only", value: 9)
        try storage.write(Data(try JSONEncoder().encode([replacement])))
        service.reload()
        XCTAssertEqual(service.published.count, 1)
        XCTAssertEqual(service.published.first?.name, "disk-only")
    }
    #endif

    #if canImport(Security)
    func testKeychainSaveUpdatesExistingItem() throws {
        let backend = HardeningFakeKeychainBackend()
        let store = KeychainKeyStore(service: "s", account: "a", backend: backend)
        let first = Encryption.generateKey()
        _ = try store.save(first)
        let second = Encryption.generateKey()
        _ = try store.save(second)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertNotEqual(keyData(first), keyData(second))
        XCTAssertEqual(keyData(second), keyData(loaded))
    }

    private func keyData(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }
    #endif
}

#if canImport(Security)
private final class HardeningFakeKeychainBackend: KeychainBackend, @unchecked Sendable {
    var storedData: Data?

    func add(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let data = (query as NSDictionary)[kSecValueData as String] as? Data else {
            return errSecParam
        }
        storedData = data
        return errSecSuccess
    }

    func copyMatching(_ query: CFDictionary, result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let storedData else { return errSecItemNotFound }
        result?.pointee = storedData as CFTypeRef
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        storedData = nil
        return errSecSuccess
    }

    func update(_ query: CFDictionary, attributes: CFDictionary) -> OSStatus {
        guard storedData != nil else { return errSecItemNotFound }
        guard let data = (attributes as NSDictionary)[kSecValueData as String] as? Data else {
            return errSecParam
        }
        storedData = data
        return errSecSuccess
    }
}
#endif
