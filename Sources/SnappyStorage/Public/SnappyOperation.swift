import Foundation
import Synchronization

// MARK: - Struct

// An operation across everything SnappyStorage keeps; a struct like SnappyError, so operations added in later versions don't break your code.
// Unchecked because UserDefaults is thread safe but not marked Sendable
public struct SnappyOperation: @unchecked Sendable {

    // MARK: Private Properties
    private let kind: Kind

    private enum Kind {
        case wipe(directories: [URL], userDefaults: [UserDefaults], keychainAccessGroups: [String])
    }

    // MARK: Public Properties

    // For logout: every file in the default location with its backups, snapshots and blob folders, the SnappyStorage.* keys in each UserDefaults, and the Keychain keys, which would otherwise survive a reinstall.
    // Folders passed with .directory, keys shared through a keychain group and iCloud blobs go only when passed or reset by the app
    public static func wipe(directories: [URL] = [], userDefaults: [UserDefaults] = [.standard], keychainAccessGroups: [String] = []) -> SnappyOperation {
        SnappyOperation(kind: .wipe(directories: directories, userDefaults: userDefaults, keychainAccessGroups: keychainAccessGroups))
    }

    // MARK: init
    private init(kind: Kind) {
        self.kind = kind
    }

    // MARK: Operations

    // Services already open forget what they loaded; let pending saves finish first, a write still running can land after a wipe
    public func run() async throws {
        switch kind {
        case .wipe(let directories, let userDefaults, let groups):
            try Wipe.run(folders: [Location.local.url()] + directories, userDefaults: userDefaults, wipes: .shared) {
                try Keychain.deleteAll(accessGroups: groups)
            }
        }
    }
}

// MARK: - WipeCounter

// Counts wipes, so services and keys cached before one are dropped
final class WipeCounter: Sendable {

    // MARK: Public Properties
    static let shared = WipeCounter()

    var current: Int { value.load(ordering: .acquiring) }

    // MARK: Private Properties
    private let value = Atomic<Int>(0)

    // MARK: Counter Operations

    func bump() {
        value.add(1, ordering: .releasing)
    }
}

// MARK: - Wipe

enum Wipe {

    // Runs every step even when one fails and throws the first error; counted only after the deletes, so a load during the wipe is forgotten too
    static func run(folders: [URL], userDefaults: [UserDefaults], wipes: WipeCounter, keychain: () throws -> Void) throws {
        var firstError: Error?
        func attempt(_ step: () throws -> Void) {
            do { try step() } catch { firstError = firstError ?? error }
        }
        Background.finish {
            attempt(keychain)
            for folder in folders {
                attempt { if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) } }
            }
            for defaults in userDefaults {
                for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) { defaults.removeObject(forKey: key) }
            }
        }
        wipes.bump()
        if let firstError { throw firstError }
    }

    private static let prefix = "SnappyStorage."
}
