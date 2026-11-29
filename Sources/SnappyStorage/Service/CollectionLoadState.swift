import Foundation

public enum CollectionLoadState: Sendable, Equatable {
    case notLoaded
    case loaded(count: Int)
    case empty
    case failed
}

public struct ServiceConfiguration: Sendable {

    // MARK: - Properties

    public var persistCoalesceInterval: TimeInterval?

    // MARK: - Lifecycle

    public init(persistCoalesceInterval: TimeInterval? = nil) {
        self.persistCoalesceInterval = persistCoalesceInterval
    }
}
