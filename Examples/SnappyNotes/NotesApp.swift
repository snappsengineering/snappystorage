import SwiftUI
import SnappyStorage

// MARK: - Model

struct Note: Storable {
    var id = UUID()
    var title: String
    var date = Date()

    static var defaultSort: [KeyPathComparator<Note>] { [KeyPathComparator(\Note.date, order: .reverse)] }
}

// The toggles, kept by a SingleValueService
struct NotesOptions: Codable, Equatable, Sendable {
    var encryptionEnabled = false
    var backupEnabled = false
}

// One file in the storage folder, as shown in the Files section
struct StoredFile: Identifiable {
    let name: String
    let size: Int
    let preview: String

    var id: String { name }
}

// MARK: - App

@main
struct NotesApp: App {

    // MARK: Private Properties
    // One store, and so one service, shared by every window
    @State private var store = NotesStore()

    var body: some Scene {
        WindowGroup { ContentView(store: store) }
    }
}

// MARK: - Store

@MainActor @Observable
final class NotesStore {

    // MARK: Public Properties
    private(set) var notes: [Note] = []
    private(set) var files: [StoredFile] = []
    var failure: Error?

    var encryptionEnabled: Bool {
        get { options.encryptionEnabled }
        set { options.encryptionEnabled = newValue; reconfigure() }
    }

    var backupEnabled: Bool {
        get { options.backupEnabled }
        set { options.backupEnabled = newValue; reconfigure() }
    }

    // The notes backup, the toggles have none
    var hasBackup: Bool {
        !settingsFailed && files.contains { $0.name.hasSuffix(".backup") }
    }

    // MARK: Private Properties
    private static let folder = URL.applicationSupportDirectory.appending(path: "SnappyNotes", directoryHint: .isDirectory)
    private let settings = SingleValueService<NotesOptions>(location: .directory(folder))
    private var options = NotesOptions()
    private var settingsFailed = false
    private var service = NotesStore.makeService(NotesOptions())
    private let exports = BlobService(folder: "Exports", location: .directory(folder))

    // MARK: Local DB Operations

    // Reads the toggles first and stops if they can't be read, guessing could open the notes with the wrong settings
    func load() async {
        await perform {
            do {
                options = try await settings.load() ?? NotesOptions()
                settingsFailed = false
            } catch {
                settingsFailed = true
                throw error
            }
            service = NotesStore.makeService(options)
            _ = try await service.load()
        }
    }

    // Returns false when the save failed, so the typed text can be kept
    func add(_ title: String) async -> Bool {
        await perform { try await service.save(Note(title: title)) }
    }

    func delete(_ removed: [Note]) async {
        await perform { try await service.delete(removed) }
    }

    func restoreBackup() async {
        await perform { try await service.restoreBackup() }
    }

    // Starts fresh on the file that failed: the toggles, or the notes
    func reset() async {
        if settingsFailed {
            guard await perform({ try await settings.reset() }) else { return }
            await load()
        } else {
            await perform { try await service.reset() }
        }
    }

    // Plain bytes in their own folder, ready to share
    func exportCSV() async {
        await perform { try await exports.save(NotesStore.csv(notes), named: "notes.csv") }
    }

    // MARK: Private

    private static func makeService(_ options: NotesOptions) -> Service<Note> {
        Service<Note>(encryptionEnabled: options.encryptionEnabled, backupEnabled: options.backupEnabled, location: .directory(folder))
    }

    // A service's settings are fixed, so a toggle saves them and loads a new service, which converts the file
    private func reconfigure() {
        Task {
            guard await perform({ try await settings.save(options) }) else { return }
            await load()
        }
    }

    // Refreshes notes and files on success, keeps the error otherwise
    @discardableResult
    private func perform(_ operation: () async throws -> Void) async -> Bool {
        defer { files = NotesStore.readFiles() }
        do {
            try await operation()
            notes = service.storedObjects
            failure = nil
            return true
        } catch {
            failure = error
            return false
        }
    }

    // Quotes every field, doubling quotes inside it
    private static func csv(_ notes: [Note]) -> Data {
        let field = { (text: String) in "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let rows = notes.map { field($0.title) + "," + field($0.date.ISO8601Format()) }
        return Data((["title,date"] + rows).joined(separator: "\n").utf8)
    }

    // Encrypted files start with SNAPPYAES1, plain files are readable; subfolders such as Exports are listed as Exports/name
    private static func readFiles() -> [StoredFile] {
        let paths = (FileManager.default.subpaths(atPath: folder.path) ?? []).sorted()
        let marker = Data("SNAPPYAES1".utf8)
        return paths.compactMap { path in
            guard let data = FileManager.default.contents(atPath: folder.appending(path: path).path) else { return nil }
            let preview = data.starts(with: marker)
                ? "Encrypted: SNAPPYAES1 " + data.dropFirst(marker.count).prefix(24).map { String(format: "%02x", $0) }.joined()
                : String(decoding: data.prefix(300), as: UTF8.self)
            return StoredFile(name: path, size: data.count, preview: preview)
        }
    }
}

// MARK: - View

struct ContentView: View {

    // MARK: Public Properties
    @Bindable var store: NotesStore

    // MARK: Private Properties
    @State private var title = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Notes") {
                    ForEach(store.notes) { Text($0.title) }
                        .onDelete { offsets in
                            let removed = offsets.map { store.notes[$0] }
                            Task { await store.delete(removed) }
                        }
                }
                Section("Files") {
                    ForEach(store.files) { file in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(file.name) · \(file.size) bytes").font(.headline)
                            Text(file.preview).font(.caption.monospaced()).lineLimit(4).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Notes")
            .toolbar {
                Toggle("Encrypt", isOn: $store.encryptionEnabled)
                Toggle("Backup", isOn: $store.backupEnabled)
                Button("Export CSV") { Task { await store.exportCSV() } }
            }
            .safeAreaInset(edge: .bottom) {
                TextField("New note", text: $title).textFieldStyle(.roundedBorder).padding()
                    .onSubmit(add)
            }
            .task { await store.load() }
            .alert("Storage Error", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) {
                if canStartFresh {
                    if store.hasBackup {
                        Button("Restore Backup") { Task { await store.restoreBackup() } }
                    }
                    Button("Start Fresh", role: .destructive) { Task { await store.reset() } }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.failure?.localizedDescription ?? "")
            }
        }
    }

    // MARK: Private

    // Only an unreadable file is worth discarding, a newer schema needs an app update
    private var canStartFresh: Bool {
        guard let error = store.failure as? SnappyError else { return false }
        return [.corrupted, .keyNotFound, .decryptionFailed, .backupNotFound].contains(error)
    }

    // Keeps the typed text until the save succeeds
    private func add() {
        guard !title.isEmpty else { return }
        let text = title
        Task {
            guard await store.add(text) else { return }
            if title == text { title = "" }
        }
    }
}
