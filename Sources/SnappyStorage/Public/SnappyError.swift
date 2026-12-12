import Foundation
import Security

// MARK: - Struct

// A struct so new errors in later versions don't break an exhaustive switch
public struct SnappyError: Error, Hashable, Sendable {

    // MARK: Private Properties
    private let kind: Kind
    // Extra text for the description, left out of equality so `catch` matches on the kind alone
    private var detail: String?

    private enum Kind: Hashable, Sendable {
        case corrupted
        case unsupportedSchema(Int)
        case newerVersion(Int)
        case migrationFailed(Int)
        case encryptionFailed
        case decryptionFailed
        case keyNotFound
        case backupNotFound
        case invalidName
        case iCloudUnavailable
        case iCloudNotPublic
        case deviceLocked
        case keychain(OSStatus)
    }

    // MARK: Public Properties
    public static let corrupted = SnappyError(kind: .corrupted)
    public static let encryptionFailed = SnappyError(kind: .encryptionFailed)
    public static let decryptionFailed = SnappyError(kind: .decryptionFailed)
    public static let keyNotFound = SnappyError(kind: .keyNotFound)
    public static let backupNotFound = SnappyError(kind: .backupNotFound)
    public static let invalidName = SnappyError(kind: .invalidName)
    public static let iCloudUnavailable = SnappyError(kind: .iCloudUnavailable)
    public static let iCloudNotPublic = SnappyError(kind: .iCloudNotPublic)
    public static let deviceLocked = SnappyError(kind: .deviceLocked)

    public static func unsupportedSchema(_ schema: Int) -> SnappyError {
        SnappyError(kind: .unsupportedSchema(schema))
    }

    public static func newerVersion(_ version: Int) -> SnappyError {
        SnappyError(kind: .newerVersion(version))
    }

    public static func migrationFailed(_ version: Int) -> SnappyError {
        SnappyError(kind: .migrationFailed(version))
    }

    public static func keychain(_ status: OSStatus) -> SnappyError {
        SnappyError(kind: .keychain(status))
    }

    // The newer schema found, for unsupportedSchema
    public var schema: Int? {
        guard case .unsupportedSchema(let schema) = kind else { return nil }
        return schema
    }

    // The version in the file, for newerVersion and migrationFailed
    public var version: Int? {
        switch kind {
        case .newerVersion(let version), .migrationFailed(let version): return version
        default: return nil
        }
    }

    // The Keychain status, for keychain
    public var status: OSStatus? {
        guard case .keychain(let status) = kind else { return nil }
        return status
    }

    // Lets `catch SnappyError.corrupted` match a thrown error
    public static func ~= (pattern: SnappyError, error: any Error) -> Bool {
        (error as? SnappyError) == pattern
    }

    public static func == (lhs: SnappyError, rhs: SnappyError) -> Bool {
        lhs.kind == rhs.kind
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
    }

    // MARK: init
    private init(kind: Kind, detail: String? = nil) {
        self.kind = kind
        self.detail = detail
    }

    // A failed step, with its own error text in the description
    static func migrationFailed(_ version: Int, reason: String) -> SnappyError {
        SnappyError(kind: .migrationFailed(version), detail: reason)
    }

    // Protected files fail with EPERM before first unlock; on a Mac EPERM is a sandbox denial, so only data protection platforms map it
    static func lockedIfProtected(_ error: any Error, dataProtection: Bool = hasDataProtection) -> any Error {
        guard dataProtection, let cocoa = error as? CocoaError, cocoa.code == .fileReadNoPermission || cocoa.code == .fileWriteNoPermission else { return error }
        guard let underlying = cocoa.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(EPERM) else { return error }
        return SnappyError.deviceLocked
    }

    private static var hasDataProtection: Bool {
        #if (os(iOS) && !targetEnvironment(macCatalyst)) || os(tvOS) || os(watchOS) || os(visionOS)
        return !ProcessInfo.processInfo.isiOSAppOnMac
        #else
        return false
        #endif
    }
}

// MARK: LocalizedError

extension SnappyError: LocalizedError {

    public var errorDescription: String? {
        switch kind {
        case .corrupted: return "The stored file is unreadable or was changed outside SnappyStorage."
        case .newerVersion(let version): return "The stored file uses version \(version), which is newer than this version of the app supports."
        case .migrationFailed(let version): return "The stored file at version \(version) could not be migrated" + (detail.map { ": \($0)" } ?? ".")
        case .unsupportedSchema(let schema): return "The stored file uses schema \(schema), which is newer than this version of SnappyStorage supports."
        case .encryptionFailed: return "The data could not be encrypted."
        case .decryptionFailed: return "The stored file could not be decrypted with the key in the Keychain, or it was damaged."
        case .keyNotFound: return "The stored file is encrypted, but its key is not in the Keychain."
        case .backupNotFound: return "There is no backup to restore."
        case .invalidName: return "The name must be a plain file name: not empty, without \"/\", not starting with \".\" and not ending in \".backup\"."
        case .iCloudUnavailable: return "iCloud is not available: the user is not signed in, iCloud Drive is off for the app, or the app lacks the iCloud Documents capability."
        case .iCloudNotPublic: return "visibleInFiles needs NSUbiquitousContainerIsDocumentScopePublic set to true for the container under NSUbiquitousContainers in the app's Info.plist."
        case .deviceLocked: return "Protected data isn't available yet: the device hasn't been unlocked since it restarted. Try again after the user unlocks it."
        case .keychain(let status): return "Keychain error \(status): \(SecCopyErrorMessageString(status, nil) as String? ?? "unknown")."
        }
    }
}
