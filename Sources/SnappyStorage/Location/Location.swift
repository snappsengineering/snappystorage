import Foundation

struct Location {

    // MARK: - Properties

    var destination: Destination
    var file: File
}

extension Location {

    // MARK: - URL

    func fileURL() throws -> URL {
        try file.validateNameForStorage()
        return try destination.url(for: file)
    }
}
