import Foundation

public enum StorageError: LocalizedError {

    case fileDoesNotExist
    case directoryCreationFailed(String)
    case ioError(Error)

    public var errorDescription: String? {
        switch self {
        case .fileDoesNotExist: return "Storage file does not exist"
        case .directoryCreationFailed(let p): return "Failed to create directory: \(p)"
        case .ioError(let e): return "I/O error: \(e.localizedDescription)"
        }
    }
}
