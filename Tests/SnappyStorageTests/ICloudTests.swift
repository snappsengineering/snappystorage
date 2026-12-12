import Foundation
import Testing
@testable import SnappyStorage

// MARK: - Helpers

private func publicInfo() -> [String: Any] {
    ["NSUbiquitousContainers": ["iCloud.com.example.app": ["NSUbiquitousContainerIsDocumentScopePublic": true]]]
}

private func tempContainer() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

private func makeCloud(_ container: URL?, _ visibility: ICloudVisibility, info: [String: Any]? = publicInfo()) -> BlobService {
    BlobService(folder: "Recordings", iCloud: visibility, containerURL: { container }, infoDictionary: info)
}

// MARK: - Tests

@Suite struct ICloudTests {

    @Test func visibleFilesGoInDocuments() async throws {
        let container = tempContainer()
        try await makeCloud(container, .visibleInFiles).save(Data("x".utf8), named: "a.csv")
        let url = container.appendingPathComponent("Documents/Recordings/a.csv")
        #expect(try Data(contentsOf: url) == Data("x".utf8))
    }

    @Test func hiddenFilesStayOutOfDocuments() async throws {
        let container = tempContainer()
        try await makeCloud(container, .hidden, info: nil).save(Data("x".utf8), named: "a.csv")
        #expect(FileManager.default.fileExists(atPath: container.appendingPathComponent("Recordings/a.csv").path))
        #expect(!FileManager.default.fileExists(atPath: container.appendingPathComponent("Documents").path))
    }

    @Test func visibleWithoutPublicScopeThrows() async throws {
        let notPublic: [String: Any] = ["NSUbiquitousContainers": ["iCloud.com.example.app": ["NSUbiquitousContainerIsDocumentScopePublic": false]]]
        for info in [nil, notPublic] {
            await #expect(throws: SnappyError.iCloudNotPublic) { try await makeCloud(tempContainer(), .visibleInFiles, info: info).save(Data(), named: "a.csv") }
        }
    }

    @Test func missingContainerThrows() async throws {
        let service = makeCloud(nil, .hidden)
        await #expect(throws: SnappyError.iCloudUnavailable) { try await service.load(named: "a.csv") }
        await #expect(throws: SnappyError.iCloudUnavailable) { try await service.names() }
    }

    @Test func signedOutThrowsWithoutLookingUpTheContainer() async throws {
        nonisolated(unsafe) var lookups = 0
        let service = BlobService(folder: "Recordings", iCloud: .hidden, containerURL: { lookups += 1; return tempContainer() }, identityToken: { nil }, infoDictionary: nil)
        await #expect(throws: SnappyError.iCloudUnavailable) { try await service.names() }
        #expect(lookups == 0)
    }

    @Test func accountChangeLooksUpTheContainerAgain() async throws {
        nonisolated(unsafe) var lookups = 0
        nonisolated(unsafe) var account = "a"
        let first = tempContainer(), second = tempContainer()
        let service = BlobService(folder: "Recordings", iCloud: .hidden, containerURL: { lookups += 1; return account == "a" ? first : second }, identityToken: { NSString(string: account) }, infoDictionary: nil)
        try await service.save(Data("1".utf8), named: "a.csv")
        try await service.save(Data("2".utf8), named: "b.csv")
        #expect(lookups == 1)
        account = "b"
        #expect(try await service.names() == [])
        #expect(lookups == 2)
        #expect(FileManager.default.fileExists(atPath: first.appendingPathComponent("Recordings/b.csv").path))
    }

    @Test func roundTripListAndDelete() async throws {
        let service = makeCloud(tempContainer(), .visibleInFiles)
        try await service.save(Data("1".utf8), named: "b.csv")
        try await service.save(Data("2".utf8), named: "a.csv")
        #expect(try await service.names() == ["a.csv", "b.csv"])
        #expect(try await service.load(named: "a.csv") == Data("2".utf8))
        try await service.delete(named: "a.csv")
        #expect(try await service.load(named: "a.csv") == nil)
        try await service.reset()
        #expect(try await service.names() == [])
    }

    @Test func notDownloadedFilesAreListedByName() async throws {
        let container = tempContainer()
        let service = makeCloud(container, .hidden)
        try await service.save(Data("1".utf8), named: "a.csv")
        try Data().write(to: container.appendingPathComponent("Recordings/.b.m4a.icloud"))
        #expect(try await service.names() == ["a.csv", "b.m4a"])
    }

    @Test func bytesStartingWithTheMarkerLoadAsTheyAre() async throws {
        let service = makeCloud(tempContainer(), .hidden)
        let data = Data("SNAPPYAES1 not ours".utf8)
        try await service.save(data, named: "a.bin")
        #expect(try await service.load(named: "a.bin") == data)
    }

    @Test func noBackupIsKept() async throws {
        let container = tempContainer()
        let service = makeCloud(container, .visibleInFiles)
        try await service.save(Data("1".utf8), named: "a.csv")
        try await service.save(Data("2".utf8), named: "a.csv")
        #expect(try FileManager.default.contentsOfDirectory(atPath: container.appendingPathComponent("Documents/Recordings").path) == ["a.csv"])
        await #expect(throws: SnappyError.backupNotFound) { try await service.restoreBackup(named: "a.csv") }
    }
}
