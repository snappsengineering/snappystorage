import Foundation

struct Storage {

    // MARK: - Properties

    private let fileURL: () throws -> URL
    private let legacyURL: URL?

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    // MARK: - Lifecycle

    init(destination: Destination, fileName: String) {
        fileURL = { try destination.url(for: fileName) }
        legacyURL = destination.legacyURL(for: fileName)
    }

    init(url: URL, legacyURL: URL? = nil) {
        fileURL = { url }
        self.legacyURL = legacyURL
    }

    // MARK: - Reading

    // Decoded file contents, or nil when there's no file yet.
    func read<T: Decodable>(_ type: T.Type) throws -> T? {
        let url = try preparedURL()
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(type, from: Data(contentsOf: url))
    }

    // MARK: - Writing

    // Writes the whole file at once, creating its folder if needed.
    func write<T: Encodable>(_ value: T) throws {
        let url = try preparedURL()
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Deletion

    func remove() throws {
        let url = try preparedURL()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    // MARK: - Private

    // The file URL, after moving a file an earlier version left in Documents.
    private func preparedURL() throws -> URL {
        let url = try fileURL()
        try moveLegacyFile(to: url)
        return url
    }

    // Copies the old file over once, and removes it only after the copy succeeds.
    private func moveLegacyFile(to url: URL) throws {
        let fileManager = FileManager.default
        guard let legacyURL, fileManager.fileExists(atPath: legacyURL.path), !fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.copyItem(at: legacyURL, to: url)
        try? fileManager.removeItem(at: legacyURL)
    }
}
