import Foundation

public protocol Storable: Codable, Hashable, Identifiable {
    var id: String { get }
}

extension Storable {

    // MARK: - ID

    // A random hex id, such as "3FA9C01B7E2D".
    public static func generateHexID(length: Int = 12) -> String {
        let digits = "0123456789ABCDEF"
        return String((0..<length).map { _ in digits.randomElement()! })
    }

    // MARK: - Equality

    // Two items are the same item when their ids match.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
