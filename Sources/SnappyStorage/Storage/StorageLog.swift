import Foundation
#if canImport(os)
import os
#endif

enum StorageLog {

    /// Invoked for each warning (for tests).
    internal static var warningProbe: (@Sendable (String, String) -> Void)?

    static func warning(_ message: String, category: String) {
        warningProbe?(message, category)
        #if canImport(os)
        Logger(subsystem: "com.snappsengineering.snappystorage", category: category)
            .warning("\(message)")
        #else
        print("SnappyStorage warning [\(category)]: \(message)")
        #endif
    }
}
