import Foundation
import Testing
@testable import SnappyStorage

// MARK: - Helpers

struct Settings: Codable, Equatable, Sendable {
    var theme = "light"
    var count = 0
}

private func makeSettings(_ location: Location, encrypted: Bool = false, backup: Bool = false, keys: MemoryKeyStore = MemoryKeyStore()) -> SingleValueService<Settings> {
    SingleValueService<Settings>(name: "Settings", encryptionEnabled: encrypted, backupEnabled: backup, location: location, keyStore: keys)
}

private func settingsURL(_ location: Location) throws -> URL {
    try location.url().appendingPathComponent("Settings.json")
}

// MARK: - Tests

@Suite struct SingleValueServiceTests {

    @Test func firstLoadIsNil() async throws {
        #expect(try await makeSettings(tempLocation()).load() == nil)
    }

    @Test func saveRoundTrips() async throws {
        let location = tempLocation()
        let service = makeSettings(location)
        let value = Settings(theme: "dark", count: 3)
        try await service.save(value)
        #expect(service.storedValue == value)
        #expect(try await makeSettings(location).load() == value)
    }

    @Test func defaultNameIsTheTypeName() async throws {
        let location = tempLocation()
        try await SingleValueService<Settings>(location: location).save(Settings())
        #expect(FileManager.default.fileExists(atPath: try settingsURL(location).path))
    }

    @Test func fileHasTypeSchemaAndValue() async throws {
        let location = tempLocation()
        try await makeSettings(location).save(Settings(theme: "dark", count: 1))
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL(location))) as? [String: Any])
        #expect(json["type"] as? String == "Settings")
        #expect(json["schema"] as? Int == 1)
        #expect(json["version"] as? Int == 1)
        #expect((json["value"] as? [String: Any])?["theme"] as? String == "dark")
    }

    @Test func deleteRemovesTheFile() async throws {
        let location = tempLocation()
        let service = makeSettings(location)
        try await service.save(Settings())
        try await service.delete()
        #expect(service.storedValue == nil)
        #expect(!FileManager.default.fileExists(atPath: try settingsURL(location).path))
    }

    @Test func corruptedFileBlocksSaveUntilReset() async throws {
        let location = tempLocation()
        try Data("not json".utf8).write(to: settingsURL(location))
        let service = makeSettings(location)
        await #expect(throws: SnappyError.corrupted) { try await service.save(Settings()) }
        #expect(try Data(contentsOf: settingsURL(location)) == Data("not json".utf8))
        try await service.reset()
        try await service.save(Settings(count: 1))
        #expect(try await makeSettings(location).load() == Settings(count: 1))
    }

    @Test func newerSchemaIsNotOverwritten() async throws {
        let location = tempLocation()
        let newer = Data(#"{"type":"Settings","schema":2,"value":{}}"#.utf8)
        try newer.write(to: settingsURL(location))
        let service = makeSettings(location)
        await #expect(throws: SnappyError.unsupportedSchema(2)) { try await service.save(Settings()) }
        await #expect(throws: SnappyError.unsupportedSchema(2)) { try await service.delete() }
        #expect(try Data(contentsOf: settingsURL(location)) == newer)
    }

    @Test func otherTypeTagIsCorrupted() async throws {
        let location = tempLocation()
        try Data(#"{"type":"Other","schema":1,"version":1,"value":{"theme":"x","count":0}}"#.utf8).write(to: settingsURL(location))
        await #expect(throws: SnappyError.corrupted) { try await makeSettings(location).load() }
    }

    @Test func encryptedValueRoundTripsAndConverts() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let value = Settings(theme: "secret")
        try await makeSettings(location, encrypted: true, keys: keys).save(value)
        let raw = try Data(contentsOf: settingsURL(location))
        #expect(Crypt.isEncrypted(raw))
        #expect(raw.range(of: Data("secret".utf8)) == nil)
        #expect(try await makeSettings(location, keys: keys).load() == value)
        #expect(!Crypt.isEncrypted(try Data(contentsOf: settingsURL(location))))
    }

    @Test func missingKeyThrowsAndKeepsTheFile() async throws {
        let location = tempLocation()
        try await makeSettings(location, encrypted: true).save(Settings())
        let raw = try Data(contentsOf: settingsURL(location))
        await #expect(throws: SnappyError.keyNotFound) { try await makeSettings(location, encrypted: true).load() }
        #expect(try Data(contentsOf: settingsURL(location)) == raw)
    }

    @Test func restoreBackupUndoesSave() async throws {
        let location = tempLocation()
        let service = makeSettings(location, backup: true)
        try await service.save(Settings(count: 1))
        try await service.save(Settings(count: 2))
        try await service.restoreBackup()
        #expect(service.storedValue == Settings(count: 1))
    }

    @Test func restoreBackupUndoesDelete() async throws {
        let location = tempLocation()
        let service = makeSettings(location, backup: true)
        try await service.save(Settings(count: 1))
        try await service.delete()
        try await service.restoreBackup()
        #expect(try await makeSettings(location).load() == Settings(count: 1))
    }

    @Test func deleteMovesTheFileToTheBackup() async throws {
        let location = tempLocation()
        let service = makeSettings(location, backup: true)
        try await service.save(Settings(count: 1))
        try await service.save(Settings(count: 2))
        let raw = try Data(contentsOf: settingsURL(location))
        try await service.delete()
        #expect(try FileManager.default.contentsOfDirectory(atPath: location.url().path) == ["Settings.json.backup"])
        #expect(try Data(contentsOf: location.url().appendingPathComponent("Settings.json.backup")) == raw)
    }

    @Test func unreadableBackupIsRejected() async throws {
        let location = tempLocation()
        let service = makeSettings(location, backup: true)
        try await service.save(Settings(count: 1))
        try await service.save(Settings(count: 2))
        try Data("not json".utf8).write(to: location.url().appendingPathComponent("Settings.json.backup"))
        await #expect(throws: SnappyError.corrupted) { try await service.restoreBackup() }
        #expect(try await makeSettings(location).load() == Settings(count: 2))
    }
}
