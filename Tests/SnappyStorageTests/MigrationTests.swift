import Foundation
import Testing
@testable import SnappyStorage

// MARK: - Helpers

// Version 1 had text, version 2 renamed it to body, version 3 added pinned
struct Memo: Storable {
    var id: UUID
    var body: String
    var pinned: Bool

    static var version: Int { 3 }

    static func migrate(_ object: inout [String: Any], from version: Int) throws {
        switch version {
        case 1: object["body"] = object.removeValue(forKey: "text")
        case 2: object["pinned"] = false
        default: break
        }
    }
}

private struct StepError: LocalizedError {
    var errorDescription: String? { "this memo can't be migrated" }
}

// Same file as Memo, with a step that refuses
private struct BrokenMemo: Storable {
    var id: UUID
    var body: String

    static var storageName: String { "Memo" }
    static var version: Int { 2 }

    static func migrate(_ object: inout [String: Any], from version: Int) throws {
        throw StepError()
    }
}

// Same file as Memo, with a forgotten step
private struct ForgetfulMemo: Storable {
    var id: UUID
    var body: String

    static var storageName: String { "Memo" }
    static var version: Int { 2 }
}

struct Profile: Codable, Equatable, Sendable, Versioned {
    var fullName: String

    static var version: Int { 2 }

    static func migrate(_ object: inout [String: Any], from version: Int) throws {
        if version == 1 { object["fullName"] = object.removeValue(forKey: "name") }
    }
}

private let memoID = UUID()

@discardableResult
private func writeMemoFile(_ location: Location, _ json: String) throws -> Data {
    let data = Data(json.utf8)
    try data.write(to: location.url().appendingPathComponent("Memo.json"))
    return data
}

@discardableResult
private func writeVersion1(_ location: Location) throws -> Data {
    try writeMemoFile(location, #"{"type":"Memo","schema":1,"version":1,"items":[{"id":"\#(memoID.uuidString)","text":"hi"}]}"#)
}

private func memoFile(_ location: Location, _ suffix: String = "") throws -> Data {
    try Data(contentsOf: location.url().appendingPathComponent("Memo.json" + suffix))
}

private func fileVersion(_ data: Data) throws -> Int? {
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    return json["version"] as? Int
}

private func memos(_ location: Location, encrypted: Bool = false, backup: Bool = false, keys: MemoryKeyStore = MemoryKeyStore()) -> Service<Memo> {
    Service<Memo>(encryptionEnabled: encrypted, backupEnabled: backup, location: location, keyStore: keys)
}

// MARK: - Tests

@Suite struct MigrationTests {

    @Test func fileWithoutVersionRunsEveryStep() async throws {
        let location = tempLocation()
        try writeVersion1(location)
        let loaded = try await memos(location).load()
        #expect(loaded == [Memo(id: memoID, body: "hi", pinned: false)])
        #expect(try fileVersion(memoFile(location)) == 3)
    }

    @Test func snapshotHoldsTheBytesFromBeforeTheMigration() async throws {
        let location = tempLocation()
        let original = try writeVersion1(location)
        try await memos(location).load()
        #expect(try memoFile(location, ".premigration") == original)
        #expect(!FileManager.default.fileExists(atPath: try location.url().appendingPathComponent("Memo.json.backup").path))
    }

    @Test func currentFileIsNotRewrittenOrSnapshotted() async throws {
        let location = tempLocation()
        try await memos(location).save(Memo(id: memoID, body: "hi", pinned: true))
        let written = try memoFile(location)
        #expect(try fileVersion(written) == 3)
        try await memos(location).load()
        #expect(try memoFile(location) == written)
        #expect(!FileManager.default.fileExists(atPath: try location.url().appendingPathComponent("Memo.json.premigration").path))
    }

    @Test func throwingStepKeepsTheFileAndBlocksWrites() async throws {
        let location = tempLocation()
        let original = try writeVersion1(location)
        let service = Service<BrokenMemo>(encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore())
        do {
            try await service.load()
            Issue.record("load should throw")
        } catch let error as SnappyError {
            #expect(error == .migrationFailed(1))
            #expect(error.version == 1)
            #expect(error.localizedDescription.contains("this memo can't be migrated"))
        }
        await #expect(throws: SnappyError.migrationFailed(1)) { try await service.save(BrokenMemo(id: UUID(), body: "x")) }
        #expect(try memoFile(location) == original)
        #expect(!FileManager.default.fileExists(atPath: try location.url().appendingPathComponent("Memo.json.premigration").path))
    }

    @Test func failedMigrationRetriesWithFixedSteps() async throws {
        let location = tempLocation()
        try writeVersion1(location)
        let broken = Service<BrokenMemo>(encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore())
        await #expect(throws: SnappyError.migrationFailed(1)) { try await broken.load() }
        #expect(try await memos(location).load().map(\.body) == ["hi"])
    }

    @Test func forgottenStepThatDoesNotDecodeFails() async throws {
        let location = tempLocation()
        let original = try writeVersion1(location)
        let service = Service<ForgetfulMemo>(encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore())
        await #expect(throws: SnappyError.migrationFailed(1)) { try await service.load() }
        #expect(try memoFile(location) == original)
    }

    @Test func newerVersionIsNotOverwritten() async throws {
        let location = tempLocation()
        let newer = try writeMemoFile(location, #"{"type":"Memo","schema":1,"version":5,"items":[]}"#)
        let service = memos(location)
        await #expect(throws: SnappyError.newerVersion(5)) { try await service.load() }
        await #expect(throws: SnappyError.newerVersion(5)) { try await service.save(Memo(id: UUID(), body: "x", pinned: false)) }
        #expect(try memoFile(location) == newer)
    }

    @Test func encryptedFileMigratesAndSnapshotStaysEncrypted() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let plain = Data(#"{"type":"Memo","schema":1,"version":1,"items":[{"id":"\#(memoID.uuidString)","text":"secret"}]}"#.utf8)
        let encrypted = try Crypt(isEnabled: true, keyStore: keys).encrypt(plain)
        try encrypted.write(to: location.url().appendingPathComponent("Memo.json"))
        #expect(try await memos(location, encrypted: true, keys: keys).load().map(\.body) == ["secret"])
        #expect(try memoFile(location, ".premigration") == encrypted)
        #expect(Crypt.isEncrypted(try memoFile(location)))
    }

    @Test func backupHoldsThePreMigrationFileWhenEnabled() async throws {
        let location = tempLocation()
        let original = try writeVersion1(location)
        try await memos(location, backup: true).load()
        #expect(try memoFile(location, ".backup") == original)
    }

    @Test func restoreMigrationCopyDropsLaterSavesAndMigratesAgain() async throws {
        let location = tempLocation()
        try writeVersion1(location)
        let service = memos(location)
        try await service.load()
        try await service.save(Memo(id: UUID(), body: "later", pinned: true))
        try await service.restoreMigrationCopy()
        #expect(service.storedObjects == [Memo(id: memoID, body: "hi", pinned: false)])
        #expect(try fileVersion(memoFile(location)) == 3)
    }

    @Test func restoreMigrationCopyWithoutSnapshotThrows() async throws {
        await #expect(throws: SnappyError.backupNotFound) { try await memos(tempLocation()).restoreMigrationCopy() }
    }

    @Test func resetKeepsTheSnapshot() async throws {
        let location = tempLocation()
        try writeVersion1(location)
        let service = memos(location)
        try await service.load()
        try await service.reset()
        try await service.restoreMigrationCopy()
        #expect(service.storedObjects.map(\.body) == ["hi"])
    }

    @Test func singleValueObjectMigrates() async throws {
        let location = tempLocation()
        let original = Data(#"{"type":"Profile","schema":1,"version":1,"value":{"name":"Ada"}}"#.utf8)
        try original.write(to: location.url().appendingPathComponent("Profile.json"))
        let service = SingleValueService<Profile>(name: "Profile", encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore())
        #expect(try await service.load() == Profile(fullName: "Ada"))
        #expect(try Data(contentsOf: location.url().appendingPathComponent("Profile.json.premigration")) == original)
        #expect(try fileVersion(Data(contentsOf: location.url().appendingPathComponent("Profile.json"))) == 2)
    }

    @Test func unversionedValueWithNewerFileThrows() async throws {
        let location = tempLocation()
        try Data(#"{"type":"Count","schema":1,"version":2,"value":3}"#.utf8).write(to: location.url().appendingPathComponent("Count.json"))
        let service = SingleValueService<Int>(name: "Count", encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore())
        await #expect(throws: SnappyError.newerVersion(2)) { try await service.load() }
    }

    @Test func unversionedValueWritesVersionOne() async throws {
        let location = tempLocation()
        try await SingleValueService<Int>(name: "Count", encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore()).save(3)
        #expect(try fileVersion(Data(contentsOf: location.url().appendingPathComponent("Count.json"))) == 1)
    }
}
