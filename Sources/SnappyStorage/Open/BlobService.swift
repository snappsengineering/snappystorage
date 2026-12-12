import Foundation

// MARK: - Protocol

public protocol BlobServiceProtocol {
    func names() async throws -> [String]
    func load(named name: String) async throws -> Data?
    func save(_ data: Data, named name: String) async throws
    func delete(named name: String) async throws
    func reset() async throws
    func restoreBackup(named name: String) async throws
}

// MARK: - BlobService

open class BlobService: BlobServiceProtocol, @unchecked Sendable {

    // MARK: Private Properties
    private let lock = NSLock()
    private let files: FileStore

    // MARK: init
    // Files go in their own folder, the key lives in the Keychain as SnappyStorage.<folder>
    public init(folder: String, encryptionEnabled: Bool = false, backupEnabled: Bool = false, location: Location = .local) {
        let keychain = Keychain(service: "SnappyStorage.\(folder)")
        self.files = FileStore(location: location, folder: folder, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keychain), backupEnabled: backupEnabled)
    }

    // Files go in the app's first iCloud container as they are, without encryption or backups, so they open on every device
    public init(folder: String, iCloud visibility: ICloudVisibility) {
        let container = ICloudContainer(visibility: visibility, containerURL: { FileManager.default.url(forUbiquityContainerIdentifier: nil) }, identityToken: { FileManager.default.ubiquityIdentityToken as? NSObject }, infoDictionary: Bundle.main.infoDictionary)
        self.files = FileStore(base: container.url, folder: folder, crypt: nil, backupEnabled: false, coordinated: true)
    }

    init(folder: String, encryptionEnabled: Bool, backupEnabled: Bool, location: Location, keyStore: KeyStore) {
        self.files = FileStore(location: location, folder: folder, crypt: Crypt(isEnabled: encryptionEnabled, keyStore: keyStore), backupEnabled: backupEnabled)
    }

    init(folder: String, iCloud visibility: ICloudVisibility, containerURL: @escaping () -> URL?, identityToken: @escaping () -> NSObject? = { NSString(string: "account") }, infoDictionary: [String: Any]?) {
        let container = ICloudContainer(visibility: visibility, containerURL: containerURL, identityToken: identityToken, infoDictionary: infoDictionary)
        self.files = FileStore(base: container.url, folder: folder, crypt: nil, backupEnabled: false, coordinated: true)
    }

    // MARK: Local DB Operations

    // Stored names in order, backups left out
    open func names() async throws -> [String] {
        try lock.withLock { try files.names() }
    }

    // Nil when nothing is stored under the name, rewrites the file when encryption was switched on or off
    open func load(named name: String) async throws -> Data? {
        try lock.withLock {
            try validate(name)
            guard let file = try files.read(name) else { return nil }
            if file.needsConversion { try files.write(file.data, to: name) }
            return file.data
        }
    }

    // Replaces whatever is stored under the name without reading it first
    open func save(_ data: Data, named name: String) async throws {
        try lock.withLock {
            try validate(name)
            try files.write(data, to: name)
        }
    }

    // With backupEnabled, restoreBackup(named:) brings it back
    open func delete(named name: String) async throws {
        try lock.withLock {
            try validate(name)
            try files.remove(name)
        }
    }

    // Deletes the folder, every file and backup in it
    open func reset() async throws {
        try lock.withLock { try files.deleteFolder() }
    }

    // Replaces the file with the copy kept before its last write, only if that copy can be read
    open func restoreBackup(named name: String) async throws {
        try lock.withLock {
            try validate(name)
            try files.restoreBackup(name) { _ in }
        }
    }

    // MARK: Private

    // A plain file name, so nothing lands outside the folder or over a backup
    private func validate(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.hasSuffix(".backup") else { throw SnappyError.invalidName }
    }
}
