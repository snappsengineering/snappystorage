import Foundation

public enum StorageError: LocalizedError {
    case folderNotFound(String)
    case invalidFileName(String)
    case writeBlockedWhileLoadFailed

    public var errorDescription: String? {
        switch self {
        case .folderNotFound(let name): return "Folder not found: \(name)"
        case .invalidFileName(let name): return "Invalid file name: \(name)"
        case .writeBlockedWhileLoadFailed: return "Not saved: the file couldn't be read, so it wasn't overwritten"
        }
    }
}
