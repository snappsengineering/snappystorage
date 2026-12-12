import Foundation

// MARK: - Background

enum Background {

    // Asks the system for time to finish when the app goes to the background mid-write; without that time the work still runs, only unprotected. A Mac doesn't suspend apps that way
    static func finish<R>(_ work: () throws -> R) rethrows -> R {
        #if os(macOS)
        return try work()
        #else
        let done = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "SnappyStorage write") { expired in
            guard !expired else { return }
            done.wait()
        }
        defer { done.signal() }
        return try work()
        #endif
    }
}
