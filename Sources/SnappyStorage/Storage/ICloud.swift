import Foundation

// MARK: - Enum

public enum ICloudVisibility: Sendable {
    // In the container's Documents folder, shown in the Files app under the app's name
    case visibleInFiles
    // In the container outside Documents, synced but only the app sees it
    case hidden
}

// MARK: - ICloudContainer

// Not locked itself, BlobService calls it while holding its lock
final class ICloudContainer {

    // MARK: Private Properties
    private let visibility: ICloudVisibility
    private let containerURL: () -> URL?
    private let identityToken: () -> NSObject?
    private let infoDictionary: [String: Any]?
    private var cachedURL: URL?
    private var cachedToken: NSObject?

    // MARK: init
    init(visibility: ICloudVisibility, containerURL: @escaping () -> URL?, identityToken: @escaping () -> NSObject?, infoDictionary: [String: Any]?) {
        self.visibility = visibility
        self.containerURL = containerURL
        self.identityToken = identityToken
        self.infoDictionary = infoDictionary
    }

    // MARK: Container Operations

    // Looked up again only when the iCloud account changes, the lookup can be slow; creates the folder when missing
    func url() throws -> URL {
        let token = identityToken()
        if let cachedURL, let token, cachedToken?.isEqual(token) == true { return cachedURL }
        cachedURL = nil
        guard visibility == .hidden || isDocumentScopePublic else { throw SnappyError.iCloudNotPublic }
        guard token != nil, let container = containerURL() else { throw SnappyError.iCloudUnavailable }
        let base = visibility == .visibleInFiles ? container.appendingPathComponent("Documents", isDirectory: true) : container
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        cachedURL = base
        cachedToken = token
        return base
    }

    // MARK: Private

    // The app declares this itself in Info.plist under NSUbiquitousContainers
    private var isDocumentScopePublic: Bool {
        let containers = infoDictionary?["NSUbiquitousContainers"] as? [String: Any] ?? [:]
        return containers.values.contains { ($0 as? [String: Any])?["NSUbiquitousContainerIsDocumentScopePublic"] as? Bool == true }
    }
}
