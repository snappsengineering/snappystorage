import SwiftUI
import SnappyStorage

// MARK: - Model

struct Note: Storable {
    var id = UUID()
    var title: String
    var date = Date()

    static var defaultSort: [KeyPathComparator<Note>] { [KeyPathComparator(\Note.date, order: .reverse)] }
}

// The toggles, kept encrypted in UserDefaults by a SingleValueService
struct NotesOptions: Codable, Equatable, Sendable {
    var encryptionEnabled = false
    var backupEnabled = false
}

// One file in the storage folder, or the toggles in UserDefaults, as shown in the Files section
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
    // Encrypted only to show the option, a few toggles need no secrecy
    private static let settingsKey = "SnappyStorage.NotesOptions"
    private let settings = SingleValueService<NotesOptions>(name: "NotesOptions", userDefaults: .standard, encryptionEnabled: true)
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

    // Logout: the notes folder, the toggles in UserDefaults and the keys go, then everything loads empty
    func signOut() async {
        guard await perform({ try await SnappyOperation.wipe(directories: [NotesStore.folder]).run() }) else { return }
        await load()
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

    // The UserDefaults value first, then the files; subfolders such as Exports are listed as Exports/name
    private static func readFiles() -> [StoredFile] {
        let paths = (FileManager.default.subpaths(atPath: folder.path) ?? []).sorted()
        let stored = paths.compactMap { path in
            FileManager.default.contents(atPath: folder.appending(path: path).path).map { StoredFile(name: path, size: $0.count, preview: preview($0)) }
        }
        let defaults = UserDefaults.standard.data(forKey: settingsKey).map { StoredFile(name: "UserDefaults: \(settingsKey)", size: $0.count, preview: preview($0)) }
        return (defaults.map { [$0] } ?? []) + stored
    }

    // Encrypted bytes start with SNAPPYAES1, plain ones are readable
    private static func preview(_ data: Data) -> String {
        let marker = Data("SNAPPYAES1".utf8)
        guard data.starts(with: marker) else { return String(decoding: data.prefix(300), as: UTF8.self) }
        return "Encrypted: SNAPPYAES1 " + data.dropFirst(marker.count).prefix(24).map { String(format: "%02x", $0) }.joined()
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
                Button("Sign Out", role: .destructive) { Task { await store.signOut() } }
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

    // Only an unreadable file is worth discarding; a newer schema needs an app update, deviceLocked only a later load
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
