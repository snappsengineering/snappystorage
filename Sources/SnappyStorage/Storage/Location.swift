import Foundation

// MARK: - Enum

public enum Location: Sendable {
    case local
    case directory(URL)

    // Creates the folder when missing
    func url() throws -> URL {
        let base: URL
        switch self {
        case .local:
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            base = Location.localFolder(in: support, sharedAppID: Location.sharedAppID)
        case .directory(let url):
            base = url
        }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    // MARK: Shared Mac

    // A Mac app outside the sandbox shares Application Support and the login Keychain with every other such app; its bundle id keeps its files and keys apart
    static let sharedAppID: String? = {
        #if os(macOS)
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil else { return nil }
        return Bundle.main.bundleIdentifier
        #else
        return nil
        #endif
    }()

    static func localFolder(in support: URL, sharedAppID: String?) -> URL {
        let parent = sharedAppID.map { support.appendingPathComponent($0, isDirectory: true) } ?? support
        return parent.appendingPathComponent("SnappyStorage", isDirectory: true)
    }
}
