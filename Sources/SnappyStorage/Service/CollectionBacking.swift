import Foundation

enum CollectionBacking {

    // MARK: - Collection

    /// Last duplicate id in file order wins, matching `Set` upsert semantics.
    static func normalizedCollection<T: Storable>(_ items: [T], logCategory: String? = nil) -> Set<T> {
        let droppedDuplicates = items.count - Set(items.map(\.id)).count
        if droppedDuplicates > 0, let logCategory {
            StorageLog.warning(
                "Dropped \(droppedDuplicates) duplicate id(s) while loading collection",
                category: logCategory
            )
        }
        var set = Set<T>()
        for item in items {
            set.upsert(item)
        }
        return set
    }

    static func idIndex<T: Storable>(_ items: some Sequence<T>) -> [String: T] {
        var index: [String: T] = [:]
        for item in items {
            index[item.id] = item
        }
        return index
    }
}
