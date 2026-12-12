import Foundation

// MARK: - Protocol

// Where SingleValueService keeps its bytes: files, or UserDefaults
protocol ByteStore: AnyObject {
    func read(_ name: String) throws -> (data: Data, raw: Data, needsConversion: Bool)?
    func write(_ data: Data, to name: String) throws
    func remove(_ name: String) throws
    func delete(_ name: String) throws
    func writeSnapshot(_ raw: Data, of name: String) throws
    func restoreBackup(_ name: String, validate: (Data) throws -> Void) throws
    func restoreSnapshot(_ name: String, validate: (Data) throws -> Void) throws
}

extension FileStore: ByteStore {}

// MARK: - DefaultsStore

// Small values in UserDefaults, without backups or snapshots; a suite shares them with extensions
final class DefaultsStore: ByteStore {

    // MARK: Private Properties
    private let defaults: UserDefaults
    private let crypt: Crypt

    // MARK: init
    init(defaults: UserDefaults, crypt: Crypt) {
        self.defaults = defaults
        self.crypt = crypt
    }

    // MARK: Store Operations

    // Nil when the key is missing, anything that isn't bytes was written elsewhere; needsConversion when encryption was switched on or off
    func read(_ name: String) throws -> (data: Data, raw: Data, needsConversion: Bool)? {
        guard let value = defaults.object(forKey: key(name)) else { return nil }
        guard let raw = value as? Data else { throw SnappyError.corrupted }
        let opened = try crypt.open(raw)
        return (opened.data, raw, opened.needsConversion)
    }

    func write(_ data: Data, to name: String) throws {
        defaults.set(try crypt.encrypt(data), forKey: key(name))
    }

    func remove(_ name: String) throws {
        defaults.removeObject(forKey: key(name))
    }

    func delete(_ name: String) throws {
        defaults.removeObject(forKey: key(name))
    }

    // No snapshots in UserDefaults
    func writeSnapshot(_ raw: Data, of name: String) throws {}

    func restoreBackup(_ name: String, validate: (Data) throws -> Void) throws {
        throw SnappyError.backupNotFound
    }

    func restoreSnapshot(_ name: String, validate: (Data) throws -> Void) throws {
        throw SnappyError.backupNotFound
    }

    // MARK: Private

    private func key(_ name: String) -> String {
        "SnappyStorage.\(name)"
    }
}
