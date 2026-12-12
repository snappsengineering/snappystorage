import CryptoKit
import Foundation
import Security
import Testing
@testable import SnappyStorage

// MARK: - Helpers

private func isPlainJSON(_ data: Data) -> Bool {
    (try? JSONSerialization.jsonObject(with: data)) != nil
}

private func randomKey() -> Data {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
}

// First save reports a duplicate, as if another service saved a key at the same time
private final class RacingKeyStore: KeyStore, @unchecked Sendable {
    var data: Data?
    let winner = randomKey()

    func read() throws -> Data? { data }

    func save(_ data: Data) throws {
        self.data = winner
        throw SnappyError.keychain(errSecDuplicateItem)
    }
}

// MARK: - Tests

@Suite struct EncryptionTests {

    @Test func encryptedFileRoundTrips() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let note = Note(title: "secret")
        try await makeService(location, encrypted: true, keys: keys).save(note)
        let raw = try rawFile(location)
        #expect(!isPlainJSON(raw))
        #expect(raw.range(of: Data("secret".utf8)) == nil)
        #expect(try await makeService(location, encrypted: true, keys: keys).load() == [note])
    }

    @Test func plainFileIsEncryptedOnLoad() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let note = Note(title: "a")
        try await makeService(location, keys: keys).save(note)
        #expect(isPlainJSON(try rawFile(location)))
        #expect(try await makeService(location, encrypted: true, keys: keys).load() == [note])
        #expect(!isPlainJSON(try rawFile(location)))
    }

    @Test func encryptedFileIsDecryptedWhenDisabled() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let note = Note(title: "a")
        try await makeService(location, encrypted: true, keys: keys).save(note)
        #expect(try await makeService(location, keys: keys).load() == [note])
        #expect(isPlainJSON(try rawFile(location)))
    }

    @Test func saveBeforeLoadConvertsAndKeepsItems() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        let a = Note(title: "a"), b = Note(title: "b")
        try await makeService(location, keys: keys).save(a)
        try await makeService(location, encrypted: true, keys: keys).save(b)
        #expect(!isPlainJSON(try rawFile(location)))
        #expect(try await makeService(location, encrypted: true, keys: keys).load() == [a, b])
    }

    @Test func wrongKeyFailsAndKeepsFile() async throws {
        let location = tempLocation()
        try await makeService(location, encrypted: true).save(Note(title: "a"))
        let before = try rawFile(location)
        let other = MemoryKeyStore()
        other.data = randomKey()
        let service = makeService(location, encrypted: true, keys: other)
        await #expect(throws: SnappyError.decryptionFailed) { try await service.load() }
        await #expect(throws: SnappyError.decryptionFailed) { try await service.save(Note(title: "b")) }
        #expect(try rawFile(location) == before)
    }

    @Test(arguments: [false, true])
    func missingKeyIsReportedAndKeepsFile(encrypted: Bool) async throws {
        let location = tempLocation()
        try await makeService(location, encrypted: true).save(Note(title: "a"))
        let before = try rawFile(location)
        let service = makeService(location, encrypted: encrypted)
        await #expect(throws: SnappyError.keyNotFound) { try await service.save(Note(title: "b")) }
        #expect(try rawFile(location) == before)
    }

    @Test func garbageIsCorruptedEvenWithAKey() async throws {
        let location = tempLocation(), keys = MemoryKeyStore()
        keys.data = randomKey()
        try Data("not json".utf8).write(to: location.url().appendingPathComponent("Note.json"))
        await #expect(throws: SnappyError.corrupted) { try await makeService(location, keys: keys).load() }
        await #expect(throws: SnappyError.corrupted) { try await makeService(location, encrypted: true, keys: keys).load() }
    }

    @Test func keyIsCreatedOnlyWhenEncrypting() async throws {
        let keys = MemoryKeyStore()
        try await makeService(tempLocation(), keys: keys).save(Note(title: "a"))
        #expect(keys.data == nil)
    }

    @Test func keyIsReadOnceAndCached() async throws {
        let keys = MemoryKeyStore()
        let service = makeService(tempLocation(), encrypted: true, keys: keys)
        try await service.save(Note(title: "a"))
        try await service.save(Note(title: "b"))
        try await service.load()
        #expect(keys.reads == 1)
    }

    @Test func duplicateKeyUsesTheSavedOne() async throws {
        let location = tempLocation(), racing = RacingKeyStore()
        let note = Note(title: "a")
        try await Service<Note>(encryptionEnabled: true, backupEnabled: false, location: location, keyStore: racing).save(note)
        let winner = MemoryKeyStore()
        winner.data = racing.winner
        #expect(try await makeService(location, encrypted: true, keys: winner).load() == [note])
    }

    @Test func resetAfterMissingKeyStartsFreshAndReusesNothing() async throws {
        let location = tempLocation()
        try await makeService(location, encrypted: true).save(Note(title: "a"))
        let keys = MemoryKeyStore()
        let service = makeService(location, encrypted: true, keys: keys)
        await #expect(throws: SnappyError.keyNotFound) { try await service.load() }
        try await service.reset()
        let note = Note(title: "b")
        try await service.save(note)
        #expect(try await makeService(location, encrypted: true, keys: keys).load() == [note])
    }

    @Test func keychainErrorExposesStatus() {
        #expect(SnappyError.keychain(errSecDuplicateItem).status == errSecDuplicateItem)
        #expect(SnappyError.corrupted.status == nil)
    }

    @Test func aesRoundTripAndWrongKey() throws {
        let key = SymmetricKey(size: .bits256)
        let sealed = try SnappyAES.encrypt(Data("hello".utf8), key: key)
        #expect(try SnappyAES.decrypt(sealed, key: key) == Data("hello".utf8))
        #expect(throws: SnappyError.decryptionFailed) { try SnappyAES.decrypt(sealed, key: SymmetricKey(size: .bits256)) }
    }
}

// MARK: - Keychain

@Suite struct KeychainTests {

    // Uses the real Keychain under a unique name and removes the item afterwards
    @Test func saveReadAndDuplicate() throws {
        let name = "SnappyStorageTests.\(UUID().uuidString)"
        let keychain = Keychain(service: name)
        defer { try? keychain.delete() }
        #expect(try keychain.read() == nil)
        let key = randomKey()
        try keychain.save(key)
        #expect(try keychain.read() == key)
        #expect(throws: SnappyError.keychain(errSecDuplicateItem)) { try keychain.save(randomKey()) }
        try keychain.delete()
        #expect(try keychain.read() == nil)
    }

    @Test func sharedMacKeysUseTheBundleID() {
        #expect(Keychain.account(sharedAppID: nil) == "SnappyStorage")
        #expect(Keychain.account(sharedAppID: "com.example.app") == "SnappyStorage.com.example.app")
    }

    // A real shared group needs a signed app and extension, so only the query is checked
    @Test func accessGroupIsAddedToTheQuery() {
        let query = Keychain(service: "SnappyStorage.Flags", accessGroup: "TEAMID.group.example").query
        #expect(query[kSecAttrAccessGroup as String] as? String == "TEAMID.group.example")
        #expect(query[kSecUseDataProtectionKeychain as String] as? Bool == true)
        #expect(query[kSecAttrService as String] as? String == "SnappyStorage.Flags")
        #expect(query[kSecAttrAccount as String] as? String == Keychain.account)
    }

    @Test func noAccessGroupKeepsTheAppKeychain() {
        let query = Keychain(service: "SnappyStorage.Flags").query
        #expect(query[kSecAttrAccessGroup as String] == nil)
        #expect(query[kSecUseDataProtectionKeychain as String] == nil)
    }
}
