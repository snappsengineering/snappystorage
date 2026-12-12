import Foundation
@testable import SnappyStorage

// MARK: - Helpers

// Keeps tests off the real Keychain unless they ask for it
final class MemoryKeyStore: KeyStore, @unchecked Sendable {
    var data: Data?
    var reads = 0

    func read() throws -> Data? {
        reads += 1
        return data
    }

    func save(_ data: Data) throws {
        self.data = data
    }
}

func tempLocation() -> Location {
    .directory(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
}

func makeService(_ location: Location, encrypted: Bool = false, backup: Bool = false, keys: MemoryKeyStore = MemoryKeyStore()) -> Service<Note> {
    Service<Note>(encryptionEnabled: encrypted, backupEnabled: backup, location: location, keyStore: keys)
}

func rawFile(_ location: Location) throws -> Data {
    try Data(contentsOf: location.url().appendingPathComponent("Note.json"))
}

func backupURL(_ location: Location) throws -> URL {
    try location.url().appendingPathComponent("Note.json.backup")
}
