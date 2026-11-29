import Foundation

struct File {

    // MARK: - Properties

    var name: String
    var fileExtension: String = "json"

    var fileName: String { "\(name).\(fileExtension)" }

    // MARK: - Validation

    /// Rejects path segments that would escape the destination folder.
    /// Throws `DestinationError.urlNotFound` with the invalid name (no destination URL lookup).
    func validateNameForStorage() throws {
        guard !name.contains("/"), !name.contains("\\"), !name.contains("..") else {
            throw DestinationError.urlNotFound(name)
        }
    }
}
