import Foundation

// MARK: - FileStore

// Bytes on disk for one folder, with encryption and backups; not locked itself, services call it while holding their lock
final class FileStore {

    // MARK: Private Properties
    private let base: () throws -> URL
    private let folder: String?
    private let crypt: Crypt?
    private let backupEnabled: Bool
    private let coordinated: Bool
    private static let backupSuffix = ".backup"
    private static let snapshotSuffix = ".premigration"

    // MARK: init
    // No crypt keeps the bytes as they are, coordinated goes through NSFileCoordinator, needed for iCloud files
    init(base: @escaping () throws -> URL, folder: String? = nil, crypt: Crypt?, backupEnabled: Bool, coordinated: Bool = false) {
        self.base = base
        self.folder = folder
        self.crypt = crypt
        self.backupEnabled = backupEnabled
        self.coordinated = coordinated
    }

    convenience init(location: Location, folder: String? = nil, crypt: Crypt, backupEnabled: Bool) {
        self.init(base: location.url, folder: folder, crypt: crypt, backupEnabled: backupEnabled)
    }

    // MARK: File Operations

    // Nil when the file is missing, raw is the bytes on disk, needsConversion when they are in the other format; a coordinated read downloads an iCloud file first
    func read(_ name: String) throws -> (data: Data, raw: Data, needsConversion: Bool)? {
        try reading {
            try coordinate(reading: fileURL(name)) { url in
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                let raw = try Data(contentsOf: url)
                let opened = try open(raw)
                return (opened.data, raw, opened.needsConversion)
            }
        }
    }

    // The file is written first, then the backup is updated from the previous bytes
    func write(_ data: Data, to name: String) throws {
        try writing {
            let encrypted = try crypt?.encrypt(data) ?? data
            let previous = try coordinate(writing: fileURL(name), options: .forReplacing) { url in
                let previous = try previousBytes(at: url)
                try encrypted.write(to: url, options: .atomic)
                return previous
            }
            if backupEnabled { updateBackup(of: name, with: previous) }
        }
    }

    // Counts as a write; with backups the file is renamed to its backup in one step, so a crash can't lose it
    func remove(_ name: String) throws {
        try writing {
            let backup = try backupURL(name)
            try coordinate(writing: fileURL(name), options: .forDeleting) { url in
                guard FileManager.default.fileExists(atPath: url.path) else { return }
                guard backupEnabled else { return try FileManager.default.removeItem(at: url) }
                guard rename(url.path, backup.path) == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)]) }
            }
        }
    }

    // A missing file counts as deleted, the backup is kept
    func delete(_ name: String) throws {
        try writing {
            try coordinate(writing: fileURL(name), options: .forDeleting) { url in
                guard FileManager.default.fileExists(atPath: url.path) else { return }
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    // Removes the subfolder with every file and backup in it, never the shared base folder
    func deleteFolder() throws {
        guard folder != nil else { return }
        try writing {
            try coordinate(writing: directory(), options: .forDeleting) { url in
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    // The bytes from before a migration, as they were on disk; replaces the last snapshot and leaves the rolling backup alone
    func writeSnapshot(_ raw: Data, of name: String) throws {
        try writing { try raw.write(to: directory().appendingPathComponent(name + FileStore.snapshotSuffix), options: .atomic) }
    }

    // Stored file names, without backups or hidden files; iCloud files not downloaded yet are listed by their real name
    func names() throws -> [String] {
        try reading {
            try FileManager.default.contentsOfDirectory(atPath: directory().path)
                .map { coordinated ? FileStore.iCloudName($0) : $0 }
                .filter { !$0.hasPrefix(".") && !$0.hasSuffix(FileStore.backupSuffix) }
                .sorted()
        }
    }

    // MARK: Backup

    // Checks the backup can be read before it replaces the file
    func restoreBackup(_ name: String, validate: (Data) throws -> Void) throws {
        try restore(name, from: backupURL(name), validate: validate)
    }

    // Same for the snapshot from before the last migration, which is kept
    func restoreSnapshot(_ name: String, validate: (Data) throws -> Void) throws {
        try restore(name, from: directory().appendingPathComponent(name + FileStore.snapshotSuffix), validate: validate)
    }

    // MARK: Private

    private func restore(_ name: String, from url: URL, validate: (Data) throws -> Void) throws {
        try writing {
            guard FileManager.default.fileExists(atPath: url.path) else { throw SnappyError.backupNotFound }
            let raw = try Data(contentsOf: url)
            try validate(open(raw).data)
            try raw.write(to: fileURL(name), options: .atomic)
        }
    }

    // A protected file before first unlock throws deviceLocked
    private func reading<R>(_ body: () throws -> R) throws -> R {
        do { return try body() } catch { throw SnappyError.lockedIfProtected(error) }
    }

    // Same, and asks for time to finish when the app goes to the background
    private func writing<R>(_ body: () throws -> R) throws -> R {
        try Background.finish { try reading(body) }
    }

    private func open(_ raw: Data) throws -> (data: Data, needsConversion: Bool) {
        try crypt?.open(raw) ?? (data: raw, needsConversion: false)
    }

    private func previousBytes(at url: URL) throws -> Data? {
        guard backupEnabled, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    // Best effort, the write already succeeded; no previous file means no backup
    private func updateBackup(of name: String, with previous: Data?) {
        guard let backup = try? backupURL(name) else { return }
        if let previous {
            try? previous.write(to: backup, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: backup)
        }
    }

    // A file not downloaded yet can show as .<name>.icloud
    private static func iCloudName(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return name }
        return String(name.dropFirst().dropLast(".icloud".count))
    }

    private func coordinate<R>(reading url: URL, _ body: (URL) throws -> R) throws -> R {
        guard coordinated else { return try body(url) }
        var error: NSError?
        var result: Result<R, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { coordinatedURL in result = Result { try body(coordinatedURL) } }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private func coordinate<R>(writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> R) throws -> R {
        guard coordinated else { return try body(url) }
        var error: NSError?
        var result: Result<R, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &error) { coordinatedURL in result = Result { try body(coordinatedURL) } }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }

    // Creates the folder when missing
    private func directory() throws -> URL {
        guard let folder else { return try base() }
        let url = try base().appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func fileURL(_ name: String) throws -> URL {
        try directory().appendingPathComponent(name)
    }

    private func backupURL(_ name: String) throws -> URL {
        try directory().appendingPathComponent(name + FileStore.backupSuffix)
    }
}
