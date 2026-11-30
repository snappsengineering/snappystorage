import Foundation

public enum StorageError: LocalizedError {

    case fileDoesNotExist
    case directoryCreationFailed(String)
    case ioError(Error)
    /// A prior `load()` failed; refuse to overwrite the on-disk file until `remove()` or a successful reload.
    case writeBlockedWhileLoadFailed

    public var errorDescription: String? {
        switch self {
        case .fileDoesNotExist: return "Storage file does not exist"
        case .directoryCreationFailed(let p): return "Failed to create directory: \(p)"
        case .ioError(let e): return "I/O error: \(e.localizedDescription)"
        case .writeBlockedWhileLoadFailed: return "Write blocked: previous load failed"
        }
    }
}
