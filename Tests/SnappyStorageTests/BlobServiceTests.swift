import Foundation
import Testing
@testable import SnappyStorage

// MARK: - Helpers

private func makeBlobs(_ location: Location, encrypted: Bool = false, backup: Bool = false, keys: MemoryKeyStore = MemoryKeyStore()) -> BlobService {
    BlobService(folder: "Recordings", encryptionEnabled: encrypted, backupEnabled: backup, location: location, keyStore: keys)
}

private func blobURL(_ location: Location, _ name: String) throws -> URL {
    try location.url().appendingPathComponent("Recordings").appendingPathComponent(name)
}

// MARK: - Tests

@Suite struct BlobServiceTests {

    @Test func missingBlobIsNil() async throws {
        #expect(try await makeBlobs(tempLocation()).load(named: "a.m4a") == nil)
    }

    @Test func saveRoundTripsAsTheRawBytes() async throws {
        let location = tempLocation()
        let data = Data([0, 1, 2, 255])
        try await makeBlobs(location).save(data, named: "a.m4a")
        #expect(try Data(contentsOf: blobURL(location, "a.m4a")) == data)
        #expect(try await makeBlobs(location).load(named: "a.m4a") == data)
    }

    @Test func namesSkipBackupsAndHiddenFiles() async throws {
        let location = tempLocation()
        let service = makeBlobs(location, backup: true)
        try await service.save(Data("1".utf8), named: "b.csv")
        try await service.save(Data("2".utf8), named: "b.csv")
        try await service.save(Data("3".utf8), named: "a.csv")
        try Data().write(to: blobURL(location, ".DS_Store"))
        #expect(try await service.names() == ["a.csv", "b.csv"])
    }

    @Test func invalidNamesThrow() async throws {
        let service = makeBlobs(tempLocation())
        for name in ["", ".hidden", "../escape", "a/b", "a.csv.backup"] {
            await #expect(throws: SnappyError.invalidName) { try await service.save(Data(), named: name) }
        }
    }

    @Test func deleteRemovesTheBlob() async throws {
        let location = tempLocation()
        let service = makeBlobs(location)
        try await service.save(Data("x".utf8), named: "a.csv")
        try await service.delete(named: "a.csv")
        #expect(try await service.load(named: "a.csv") == nil)
        try await service.delete(named: "a.csv")
    }

    @Test func resetDeletesTheFolder() async throws {
        let location = tempLocation()
        let service = makeBlobs(location, backup: true)
        try await service.save(Data("1".utf8), named: "a.csv")
        try await service.save(Data("2".utf8), named: "a.csv")
        try await service.reset()
        #expect(!FileManager.default.fileExists(atPath: try location.url().appendingPathComponent("Recordings").path))
        #expect(try await service.names() == [])
        #expect(FileManager.default.fileExists(atPath: try location.url().path))
    }

    @Test func encryptedBlobRoundTripsAndConverts() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let data = Data("secret".utf8)
        try await makeBlobs(location, encrypted: true, keys: keys).save(data, named: "a.csv")
        let raw = try Data(contentsOf: blobURL(location, "a.csv"))
        #expect(Crypt.isEncrypted(raw))
        #expect(raw.range(of: data) == nil)
        #expect(try await makeBlobs(location, keys: keys).load(named: "a.csv") == data)
        #expect(try Data(contentsOf: blobURL(location, "a.csv")) == data)
    }

    @Test func wrongKeyThrowsAndKeepsTheBlob() async throws {
        let location = tempLocation()
        try await makeBlobs(location, encrypted: true).save(Data("x".utf8), named: "a.csv")
        let raw = try Data(contentsOf: blobURL(location, "a.csv"))
        let other = MemoryKeyStore()
        try await makeBlobs(tempLocation(), encrypted: true, keys: other).save(Data(), named: "b.csv")
        await #expect(throws: SnappyError.decryptionFailed) { try await makeBlobs(location, encrypted: true, keys: other).load(named: "a.csv") }
        #expect(try Data(contentsOf: blobURL(location, "a.csv")) == raw)
    }

    @Test func restoreBackupUndoesSaveAndDelete() async throws {
        let location = tempLocation()
        let service = makeBlobs(location, backup: true)
        try await service.save(Data("1".utf8), named: "a.csv")
        try await service.save(Data("2".utf8), named: "a.csv")
        try await service.restoreBackup(named: "a.csv")
        #expect(try await service.load(named: "a.csv") == Data("1".utf8))
        try await service.delete(named: "a.csv")
        try await service.restoreBackup(named: "a.csv")
        #expect(try await service.load(named: "a.csv") == Data("1".utf8))
    }

    @Test func restoreWithoutBackupThrows() async throws {
        let service = makeBlobs(tempLocation(), backup: true)
        await #expect(throws: SnappyError.backupNotFound) { try await service.restoreBackup(named: "a.csv") }
    }
}
