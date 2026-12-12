import Foundation

// MARK: - Protocol

public protocol Versioned {

    // The model's version, bump it when the stored JSON shape changes
    static var version: Int { get }

    // Moves one stored object from version to version + 1; throw to stop and keep the file as it is
    static func migrate(_ object: inout [String: Any], from version: Int) throws
}

// MARK: Defaults

public extension Versioned {

    static var version: Int { 1 }

    static func migrate(_ object: inout [String: Any], from version: Int) throws {}
}
