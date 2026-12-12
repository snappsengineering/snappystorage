import Foundation

// MARK: - Storable

extension Storable {

    // Applies defaultSort, otherwise leaves the order to the UI layer
    static func sorted(_ items: some Sequence<Self>) -> [Self] {
        let all = Array(items)
        return defaultSort.isEmpty ? all : all.sorted(using: defaultSort)
    }
}
