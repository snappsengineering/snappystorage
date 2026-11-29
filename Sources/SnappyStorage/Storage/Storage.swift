import Foundation

struct Storage {

    // MARK: - Properties

    let location: Location

    // MARK: - Reading

    func read() throws -> Data {
        try FileManager.default.data(at: location.fileURL())
    }

    // MARK: - Writing

    func write(_ data: Data) throws {
        try data.writeAtomic(to: location.fileURL())
    }

    // MARK: - Deletion

    func remove() throws {
        try FileManager.default.removeIfExists(at: location.fileURL())
    }
}
