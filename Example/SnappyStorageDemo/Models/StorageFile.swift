import Foundation

struct StorageFile: Identifiable {

    // MARK: - Properties

    let fileName: String
    let data: Data
    let modified: Date

    var id: String { fileName }

    var contents: String {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return String(decoding: data, as: UTF8.self)
        }
        return String(decoding: pretty, as: UTF8.self)
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }

    // MARK: - Loading

    // The JSON files in Application Support, where SnappyStorage saves by default.
    static func loadAll() -> [StorageFile] {
        let fileManager = FileManager.default
        guard let folder = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let urls = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles) else { return [] }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return StorageFile(fileName: url.lastPathComponent, data: data, modified: modified)
            }
            .sorted { $0.fileName < $1.fileName }
    }
}
