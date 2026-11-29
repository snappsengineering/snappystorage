import Foundation

extension FileManager {

    // MARK: - Directory

    func exists(at url: URL) -> Bool {
        fileExists(atPath: url.path)
    }

    func ensureDirectory(at fileURL: URL) throws {
        let folder = fileURL.deletingLastPathComponent()
        guard !exists(at: folder) else { return }
        do {
            try createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw StorageError.directoryCreationFailed(folder.path)
        }
    }

    func removeIfExists(at url: URL) throws {
        guard exists(at: url) else { return }
        do {
            try removeItem(at: url)
        } catch {
            throw StorageError.ioError(error)
        }
    }

    // MARK: - Reading

    func data(at url: URL) throws -> Data {
        guard exists(at: url) else { throw StorageError.fileDoesNotExist }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw StorageError.ioError(error)
        }
    }
}

extension Data {

    // MARK: - Writing

    func writeAtomic(to url: URL) throws {
        try FileManager.default.ensureDirectory(at: url)
        do {
            #if os(iOS)
            try write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try write(to: url, options: .atomic)
            #endif
        } catch {
            throw StorageError.ioError(error)
        }
    }
}
