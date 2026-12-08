/// The order of the windows on one monitor from one scan to the next.
public enum StackOrder {
    public struct Arrival<T> {
        public let id: T
        /// The window's place in the order when it was last seen here, nil for a new window.
        public let rank: Int?

        public init(id: T, rank: Int?) {
            self.id = id
            self.rank = rank
        }
    }

    /// - Parameters:
    ///   - previous: The order after the last scan.
    ///   - present: The windows found on the monitor now.
    ///   - held: Whether a window that is missing from this scan keeps its place, because it is
    ///     only briefly out of reach (an app that answers late, a window that is being resized).
    ///   - arrivals: Windows that are not in `previous`, in the order of the scan.
    /// - Returns: The new order. A window that comes back goes to its old place instead of the end,
    ///   a new window goes to the end.
    public static func merged<T: Equatable>(
        previous: [T], present: (T) -> Bool, held: (T) -> Bool, arrivals: [Arrival<T>]
    ) -> [T] {
        var order = previous.filter { present($0) || held($0) }
        let sorted = arrivals.enumerated().sorted { left, right in
            let a = left.element.rank ?? .max
            let b = right.element.rank ?? .max
            return a == b ? left.offset < right.offset : a < b
        }.map(\.element)
        for arrival in sorted where !order.contains(arrival.id) {
            if let rank = arrival.rank {
                order.insert(arrival.id, at: min(max(rank, 0), order.count))
            } else {
                order.append(arrival.id)
            }
        }
        return order
    }
}
