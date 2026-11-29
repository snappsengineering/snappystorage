import Foundation

public enum DestinationError: LocalizedError {

    case urlNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .urlNotFound(let detail): return "Destination URL not found: \(detail)"
        }
    }

    static func requiredURL(_ url: URL?, detail: String) throws -> URL {
        guard let url else { throw urlNotFound(detail) }
        return url
    }
}
