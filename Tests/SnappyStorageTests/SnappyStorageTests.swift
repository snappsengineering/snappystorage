import Foundation
import Testing
@testable import SnappyStorage

struct Note: Storable {
    var id: String
    var title: String
}

struct Settings: Codable, Equatable {
    var darkMode: Bool
}

// MARK: - Helpers

// A fresh empty folder for each test.
func tempFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Service

@Suite struct ServiceTests {

    let folder = tempFolder()

    @Test func savesAndReloads() {
        let notes = Service<Note>(destination: .custom(folder.path))
        notes.save(Note(id: "1", title: "Hello"))
        notes.save([Note(id: "2", title: "Two"), Note(id: "3", title: "Three")])

        let reloaded = Service<Note>(destination: .custom(folder.path))
        #expect(reloaded.fetchAll().count == 3)
        #expect(reloaded.fetch(id: "1")?.title == "Hello")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Note.json").path))
    }

    @Test func saveReplacesSameID() {
        let notes = Service<Note>(destination: .custom(folder.path))
        notes.save(Note(id: "1", title: "Old"))
        notes.save(Note(id: "1", title: "New"))
        #expect(notes.collection.count == 1)
        #expect(Service<Note>(destination: .custom(folder.path)).fetch(id: "1")?.title == "New")
    }

    @Test func deletes() {
        let notes = Service<Note>(destination: .custom(folder.path), fileName: "Notes")
        let a = Note(id: "a", title: "A")
        let b = Note(id: "b", title: "B")
        notes.save([a, b])
        notes.delete(a)
        #expect(Service<Note>(destination: .custom(folder.path), fileName: "Notes").fetchAll() == [b])
        notes.delete([b])
        #expect(notes.collection.isEmpty)
    }

    @Test func removeFile() throws {
        let notes = Service<Note>(destination: .custom(folder.path))
        notes.save(Note(id: "1", title: "Hello"))
        try notes.removeFile()
        #expect(notes.collection.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Note.json").path))
    }

    @Test func unreadableFileIsKept() throws {
        let url = folder.appendingPathComponent("Note.json")
        try Data("not json".utf8).write(to: url)

        let notes = Service<Note>(destination: .custom(folder.path))
        #expect(notes.loadError != nil)
        notes.save(Note(id: "1", title: "Hello"))
        #expect(notes.lastError != nil)
        #expect(try Data(contentsOf: url) == Data("not json".utf8))
    }

    @Test func invalidFileName() {
        let notes = Service<Note>(destination: .custom(folder.path), fileName: "../Note")
        #expect(notes.loadError != nil)
    }
}

// MARK: - Single value

@Suite struct SingleValueServiceTests {

    let folder = tempFolder()

    @Test func savesLoadsAndRemoves() throws {
        let settings = SingleValueService<Settings>(destination: .custom(folder.path), fileName: "Settings")
        #expect(try settings.load() == nil)
        try settings.save(Settings(darkMode: true))
        #expect(try settings.load() == Settings(darkMode: true))
        try settings.remove()
        #expect(try settings.load() == nil)
    }
}

// MARK: - Moving from Documents

@Suite struct LegacyFileTests {

    let folder = tempFolder()

    @Test func movesLegacyFileOnce() throws {
        let old = folder.appendingPathComponent("Documents/Note.json")
        let new = folder.appendingPathComponent("Application Support/Note.json")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([Note(id: "1", title: "Old")]).write(to: old)

        let notes = Service<Note>(storage: Storage(url: new, legacyURL: old))
        #expect(notes.fetch(id: "1")?.title == "Old")
        #expect(FileManager.default.fileExists(atPath: new.path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func newFileWins() throws {
        let old = folder.appendingPathComponent("old.json")
        let new = folder.appendingPathComponent("new.json")
        try JSONEncoder().encode(Settings(darkMode: false)).write(to: old)
        try JSONEncoder().encode(Settings(darkMode: true)).write(to: new)

        let settings = SingleValueService<Settings>(storage: Storage(url: new, legacyURL: old))
        #expect(try settings.load() == Settings(darkMode: true))
        #expect(FileManager.default.fileExists(atPath: old.path))
    }

    @Test func onlyApplicationSupportLooksInDocuments() {
        #expect(Destination.local(.applicationSupportDirectory).legacyURL(for: "Note.json")?.lastPathComponent == "Note.json")
        #expect(Destination.local(.cachesDirectory).legacyURL(for: "Note.json") == nil)
        #expect(Destination.custom("/tmp").legacyURL(for: "Note.json") == nil)
    }
}

// MARK: - Storable

@Suite struct StorableTests {

    @Test func hexID() {
        let id = Note.generateHexID()
        #expect(id.count == 12)
        #expect(id.allSatisfy { "0123456789ABCDEF".contains($0) })
    }

    @Test func equalByID() {
        #expect(Note(id: "1", title: "A") == Note(id: "1", title: "B"))
    }
}
