import Foundation

public enum Destination: Sendable {
    case local(FileManager.SearchPathDirectory)
    case iCloud
    case custom(String)
}

extension Destination {

    // MARK: - URL

    func url(for file: File) throws -> URL {
        try file.validateNameForStorage()
        return try folderURL().appendingPathComponent(file.fileName)
    }

    // MARK: - Private

    private func folderURL() throws -> URL {
        let fileManager = FileManager.default
        switch self {
        case .local(let directory):
            return try fileManager.url(for: directory)
        case .iCloud:
            return try fileManager.ubiquityDocumentsURL()
        case .custom(let path):
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }
}
