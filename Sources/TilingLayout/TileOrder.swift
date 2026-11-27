/// Reordering of the tiled windows on one monitor. Entries that are not tiled (floating windows)
/// keep their positions in the order.
public enum TileOrder {
    /// The second window becomes the main window, the others move up one place, and the main window goes last.
    public static func rotated<T>(_ order: [T], isTiled: (T) -> Bool) -> [T] {
        let slots = order.indices.filter { isTiled(order[$0]) }
        guard slots.count >= 2 else { return order }
        var result = order
        for (position, slot) in slots.enumerated() {
            result[slot] = order[slots[(position + 1) % slots.count]]
        }
        return result
    }

    /// Swaps `item` with its tiled neighbor. A negative offset moves it towards the main window.
    /// Returns nil when `item` is not tiled or already at that end.
    public static func moved<T: Equatable>(_ item: T, by offset: Int, in order: [T], isTiled: (T) -> Bool) -> [T]? {
        let slots = order.indices.filter { isTiled(order[$0]) }
        guard let position = slots.firstIndex(where: { order[$0] == item }),
              slots.indices.contains(position + offset) else { return nil }
        var result = order
        result.swapAt(slots[position], slots[position + offset])
        return result
    }
}
