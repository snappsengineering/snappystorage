import Foundation
import Security
import Testing
@testable import SnappyStorage

// MARK: - Helpers

private struct Token: Codable, Equatable, Sendable {
    var value: String
}

private struct StepFailed: Error {}

// Wipes only the given folder and suite, never the real Keychain or Application Support
private func wipe(_ folder: URL, _ defaults: UserDefaults? = nil, wipes: WipeCounter, keychain: () throws -> Void = {}) throws {
    try Wipe.run(folders: [folder], userDefaults: defaults.map { [$0] } ?? [], wipes: wipes, keychain: keychain)
}

private func folderURL(_ location: Location) throws -> URL {
    try location.url()
}

// MARK: - Tests

@Suite struct WipeTests {

    @Test func deletesFilesBackupsSnapshotsAndBlobFolders() async throws {
        let location = tempLocation()
        let folder = try folderURL(location)
        let notes = makeService(location, backup: true)
        try await notes.save(Note(title: "a"))
        try await notes.save(Note(title: "b"))
        try Data("old".utf8).write(to: folder.appendingPathComponent("Note.json.premigration"))
        try await BlobService(folder: "Recordings", encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore()).save(Data("x".utf8), named: "take.m4a")
        try wipe(folder, wipes: WipeCounter())
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func removesOnlySnappyStorageKeys() throws {
        let suite = "SnappyStorageTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(), forKey: "SnappyStorage.Flags")
        defaults.set(true, forKey: "SnappyStorage.Other")
        defaults.set("keep", forKey: "AppSetting")
        try wipe(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), defaults, wipes: WipeCounter())
        #expect(defaults.object(forKey: "SnappyStorage.Flags") == nil)
        #expect(defaults.object(forKey: "SnappyStorage.Other") == nil)
        #expect(defaults.string(forKey: "AppSetting") == "keep")
    }

    @Test func openServiceForgetsWhatItLoaded() async throws {
        let location = tempLocation()
        let wipes = WipeCounter()
        let notes = Service<Note>(encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore(), wipes: wipes)
        let old = Note(title: "previous user")
        try await notes.save(old)
        try wipe(folderURL(location), wipes: wipes)
        #expect(notes.storedObjects.isEmpty)
        #expect(notes.fetch(with: old.id) == nil)
        try await notes.save(Note(title: "next user"))
        #expect(try await makeService(location).load().map(\.title) == ["next user"])
    }

    @Test func openSingleValueServiceForgetsItsValue() async throws {
        let location = tempLocation()
        let wipes = WipeCounter()
        let token = SingleValueService<Token>(name: "Token", encryptionEnabled: false, backupEnabled: false, location: location, keyStore: MemoryKeyStore(), wipes: wipes)
        try await token.save(Token(value: "secret"))
        try wipe(folderURL(location), wipes: wipes)
        #expect(token.storedValue == nil)
        #expect(try await token.load() == nil)
    }

    @Test func cachedKeyIsDroppedWithTheKeychainKey() async throws {
        let location = tempLocation()
        let wipes = WipeCounter()
        let keys = MemoryKeyStore()
        let notes = Service<Note>(encryptionEnabled: true, backupEnabled: false, location: location, keyStore: keys, wipes: wipes)
        try await notes.save(Note(title: "a"))
        let oldKey = keys.data
        try wipe(folderURL(location), wipes: wipes) { keys.data = nil }
        try await notes.save(Note(title: "b"))
        #expect(keys.data != nil && keys.data != oldKey)
        #expect(try await makeService(location, encrypted: true, keys: keys).load().map(\.title) == ["b"])
    }

    @Test func keepsGoingWhenAStepFails() async throws {
        let location = tempLocation()
        let folder = try folderURL(location)
        try await makeService(location).save(Note(title: "a"))
        let wipes = WipeCounter()
        #expect(throws: StepFailed.self) { try wipe(folder, wipes: wipes) { throw StepFailed() } }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(wipes.current == 1)
    }

    @Test func keychainQueriesCoverEveryServiceAndEachGroup() {
        let queries = Keychain.deleteAllQueries(accessGroups: ["TEAMID.group.example"])
        #expect(queries.count == 2)
        #expect(queries[0][kSecAttrAccount as String] as? String == Keychain.account)
        #expect(queries[0][kSecAttrService as String] == nil)
        #expect(queries[0][kSecAttrAccessGroup as String] == nil)
        #expect(queries[1][kSecAttrAccessGroup as String] as? String == "TEAMID.group.example")
        #expect(queries[1][kSecUseDataProtectionKeychain as String] as? Bool == true)
    }
}

// MARK: - Device Locked

@Suite struct DeviceLockedTests {

    private func permissionError(_ code: CocoaError.Code, errno: Int32) -> CocoaError {
        CocoaError(code, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(errno))])
    }

    @Test func protectedFileIsDeviceLocked() {
        #expect(SnappyError.lockedIfProtected(permissionError(.fileReadNoPermission, errno: EPERM), dataProtection: true) as? SnappyError == .deviceLocked)
        #expect(SnappyError.lockedIfProtected(permissionError(.fileWriteNoPermission, errno: EPERM), dataProtection: true) as? SnappyError == .deviceLocked)
    }

    @Test func otherErrorsAreKept() {
        #expect(SnappyError.lockedIfProtected(permissionError(.fileReadNoPermission, errno: EPERM), dataProtection: false) is CocoaError)
        #expect(SnappyError.lockedIfProtected(permissionError(.fileReadNoPermission, errno: EACCES), dataProtection: true) is CocoaError)
        #expect(SnappyError.lockedIfProtected(CocoaError(.fileReadCorruptFile), dataProtection: true) is CocoaError)
    }

    @Test func keychainBeforeFirstUnlockIsDeviceLocked() {
        #expect(Keychain.error(for: errSecInteractionNotAllowed) == .deviceLocked)
        #expect(Keychain.error(for: errSecAuthFailed) == .keychain(errSecAuthFailed))
    }

    @Test func backgroundFinishReturnsAndRethrows() throws {
        #expect(Background.finish { 42 } == 42)
        #expect(throws: StepFailed.self) { try Background.finish { throw StepFailed() } }
    }
}
