import Foundation

public enum Destination: Sendable {
    case local(FileManager.SearchPathDirectory)
    case iCloud
    case custom(String)
}

extension Destination {

    // MARK: - URL

    // Full URL of a file in this destination.
    func url(for fileName: String) throws -> URL {
        guard !fileName.isEmpty, !fileName.contains("/"), !fileName.contains("..") else { throw StorageError.invalidFileName(fileName) }
        return try folderURL().appendingPathComponent(fileName)
    }

    // Where earlier versions kept the file (Documents), for the default destination only.
    func legacyURL(for fileName: String) -> URL? {
        guard case .local(.applicationSupportDirectory) = self else { return nil }
        return try? Destination.local(.documentDirectory).url(for: fileName)
    }

    // MARK: - Private

    private func folderURL() throws -> URL {
        switch self {
        case .local(let directory):
            guard let url = FileManager.default.urls(for: directory, in: .userDomainMask).first else { throw StorageError.folderNotFound("\(directory)") }
            return url
        case .iCloud:
            guard let url = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { throw StorageError.folderNotFound("iCloud") }
            return url.appendingPathComponent("Documents")
        case .custom(let path):
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }
}
