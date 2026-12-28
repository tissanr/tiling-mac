/// The windows of the last scan, to notice windows that show up again after they were out of sight
/// (minimised, or their app was hidden). Those go back to their own workspace.
public struct ScanHistory {
    public private(set) var last: Set<String> = []

    public init() {}

    /// Stores the windows of this scan and returns those of the one before.
    public mutating func record(_ keys: Set<String>) -> Set<String> {
        defer { last = keys }
        return last
    }

    /// Call when tiling is paused: the windows of every workspace are shown then, so afterwards all
    /// of them count as reappeared and return to their own workspace.
    public mutating func pause() {
        last = []
    }
}
