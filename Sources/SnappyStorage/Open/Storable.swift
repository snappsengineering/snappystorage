import Foundation

// MARK: - Protocol

public protocol Storable: Codable, Identifiable, Hashable, Sendable, Versioned where ID: Codable & Hashable & Sendable {

    // File name and type tag of the stored collection
    static var storageName: String { get }

    // Hint to the UI on how the data should be ordered
    static var defaultSort: [KeyPathComparator<Self>] { get }
}

// MARK: Defaults

public extension Storable {

    static var storageName: String { String(describing: Self.self) }

    static var defaultSort: [KeyPathComparator<Self>] { [] }
}
