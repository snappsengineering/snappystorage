import Foundation
import Testing
@testable import SnappyStorage

// MARK: - Model

struct Note: Storable {
    var id = UUID()
    var title: String
    var pinned = false

    static var defaultSort: [KeyPathComparator<Note>] { [KeyPathComparator(\Note.title)] }
}

// MARK: - Helpers

private func writeRaw(_ json: String, to location: Location) throws {
    try Data(json.utf8).write(to: location.url().appendingPathComponent("Note.json"))
}

// MARK: - Tests

@Suite struct ServiceTests {

    @Test func firstLaunchLoadsEmpty() async throws {
        let service = makeService(tempLocation())
        #expect(try await service.load().isEmpty)
    }

    @Test func firstSaveCreatesFileAndSurvivesReload() async throws {
        let location = tempLocation()
        let note = Note(title: "a")
        try await makeService(location).save(note)
        let reloaded = makeService(location)
        #expect(try await reloaded.load() == [note])
    }

    @Test func saveBeforeLoadKeepsExistingItems() async throws {
        let location = tempLocation()
        let a = Note(title: "a"), b = Note(title: "b")
        try await makeService(location).save(a)
        let service = makeService(location)
        try await service.save(b)
        #expect(service.storedObjects == [a, b])
        #expect(try await makeService(location).load() == [a, b])
    }

    @Test func deleteBeforeLoadKeepsOtherItems() async throws {
        let location = tempLocation()
        let a = Note(title: "a"), b = Note(title: "b")
        try await makeService(location).save([a, b])
        try await makeService(location).delete(a)
        #expect(try await makeService(location).load() == [b])
    }

    @Test func saveUpdatesById() async throws {
        let service = makeService(tempLocation())
        var note = Note(title: "a")
        try await service.save(note)
        note.title = "b"
        try await service.save(note)
        #expect(service.storedObjects.map(\.title) == ["b"])
    }

    @Test func deleteRemovesById() async throws {
        let service = makeService(tempLocation())
        let a = Note(title: "a"), b = Note(title: "b")
        try await service.save([a, b])
        try await service.delete(a)
        #expect(service.storedObjects == [b])
        #expect(service.fetch(with: a.id) == nil)
    }

    @Test func fetchByClosureAndPredicate() async throws {
        let service = makeService(tempLocation())
        try await service.save([Note(title: "a", pinned: true), Note(title: "b")])
        #expect(service.fetch(where: { $0.pinned }).map(\.title) == ["a"])
        let matches = try service.fetch(matching: #Predicate<Note> { $0.title == "b" })
        #expect(matches.map(\.title) == ["b"])
    }

    @Test func defaultSortOrdersStoredObjects() async throws {
        let service = makeService(tempLocation())
        try await service.save([Note(title: "c"), Note(title: "a"), Note(title: "b")])
        #expect(service.storedObjects.map(\.title) == ["a", "b", "c"])
    }

    @Test func concurrentSavesAreAllKept() async throws {
        let location = tempLocation()
        let service = makeService(location)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<50 { group.addTask { try await service.save(Note(title: "\(i)")) } }
            try await group.waitForAll()
        }
        #expect(try await makeService(location).load().count == 50)
    }

    @Test func newerSchemaIsRejected() async throws {
        let location = tempLocation()
        try writeRaw(#"{"items":[{"unknown":1}],"schema":99,"type":"Note"}"#, to: location)
        await #expect(throws: SnappyError.unsupportedSchema(99)) { try await makeService(location).load() }
    }

    @Test func wrongTypeIsCorrupted() async throws {
        let location = tempLocation()
        try writeRaw(#"{"items":[],"schema":1,"version":1,"type":"Task"}"#, to: location)
        await #expect(throws: SnappyError.corrupted) { try await makeService(location).load() }
    }

    @Test func invalidJSONIsCorrupted() async throws {
        let location = tempLocation()
        try writeRaw("not json", to: location)
        await #expect(throws: SnappyError.corrupted) { try await makeService(location).load() }
    }

    @Test func badItemsAreCorrupted() async throws {
        let location = tempLocation()
        try writeRaw(#"{"items":[{"title":1}],"schema":1,"version":1,"type":"Note"}"#, to: location)
        await #expect(throws: SnappyError.corrupted) { try await makeService(location).load() }
    }

    @Test func duplicateIdsAreCorruptedAndNotOverwritten() async throws {
        let location = tempLocation()
        let id = UUID()
        let json = #"{"items":[{"id":"\#(id)","pinned":false,"title":"a"},{"id":"\#(id)","pinned":false,"title":"b"}],"schema":1,"version":1,"type":"Note"}"#
        try writeRaw(json, to: location)
        let service = makeService(location)
        await #expect(throws: SnappyError.corrupted) { try await service.load() }
        await #expect(throws: SnappyError.corrupted) { try await service.save(Note(title: "c")) }
        let raw = try String(contentsOf: location.url().appendingPathComponent("Note.json"), encoding: .utf8)
        #expect(raw == json)
    }

    @Test func errorsMatchInCatch() async throws {
        let location = tempLocation()
        try writeRaw("not json", to: location)
        do {
            try await makeService(location).load()
            Issue.record("load should throw")
        } catch SnappyError.corrupted {
        } catch {
            Issue.record("unexpected \(error)")
        }
        #expect(SnappyError.unsupportedSchema(2) == .unsupportedSchema(2))
        #expect(SnappyError.unsupportedSchema(2) != .unsupportedSchema(3))
    }

    @Test func errorsHaveReadableDescriptions() {
        #expect(SnappyError.unsupportedSchema(2).localizedDescription.contains("schema 2"))
        #expect(!SnappyError.corrupted.localizedDescription.isEmpty)
    }

    @Test func resetDeletesUnreadableFileAndStartsEmpty() async throws {
        let location = tempLocation()
        try writeRaw("not json", to: location)
        let service = makeService(location)
        await #expect(throws: SnappyError.corrupted) { try await service.load() }
        try await service.reset()
        #expect(service.storedObjects.isEmpty)
        let note = Note(title: "a")
        try await service.save(note)
        #expect(try await makeService(location).load() == [note])
    }

    @Test func resetWithoutFileIsEmpty() async throws {
        let service = makeService(tempLocation())
        try await service.reset()
        #expect(service.storedObjects.isEmpty)
    }

    @Test func unsupportedSchemaExposesNumber() async throws {
        let location = tempLocation()
        try writeRaw(#"{"items":[],"schema":7,"type":"Note"}"#, to: location)
        do {
            try await makeService(location).load()
            Issue.record("load should throw")
        } catch let error as SnappyError {
            #expect(error.schema == 7)
        }
    }

    @Test func corruptedFileIsNotOverwrittenBySave() async throws {
        let location = tempLocation()
        try writeRaw("not json", to: location)
        let service = makeService(location)
        await #expect(throws: SnappyError.corrupted) { try await service.save(Note(title: "a")) }
        let raw = try String(contentsOf: location.url().appendingPathComponent("Note.json"), encoding: .utf8)
        #expect(raw == "not json")
    }

    @Test func sharedMacFolderIsPerApp() {
        let support = URL(fileURLWithPath: "/support")
        #expect(Location.localFolder(in: support, sharedAppID: nil).path == "/support/SnappyStorage")
        #expect(Location.localFolder(in: support, sharedAppID: "com.example.app").path == "/support/com.example.app/SnappyStorage")
    }
}
