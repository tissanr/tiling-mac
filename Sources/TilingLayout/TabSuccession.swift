import CoreGraphics

/// Native macOS tabs are separate windows that share one frame; only the selected tab is on screen.
/// Switching, opening or closing a tab therefore looks like one window vanishing and another
/// appearing in its place. This finds the vanished tab a newly visible window replaces.
public enum TabSuccession {
    public struct Candidate {
        public let id: UInt32
        public let pid: Int32
        /// Where the window was when it was last seen on screen.
        public let lastFrame: CGRect
        /// Where the window is now, or nil when it was closed.
        public let currentFrame: CGRect?
        /// Minimised into the Dock: gone from the screen, but not behind another tab.
        public let minimized: Bool

        public init(id: UInt32, pid: Int32, lastFrame: CGRect, currentFrame: CGRect?, minimized: Bool = false) {
            self.id = id
            self.pid = pid
            self.lastFrame = lastFrame
            self.currentFrame = currentFrame
            self.minimized = minimized
        }
    }

    /// - Parameter tabbed: The new window shows a tab bar. A tab that is not selected keeps the frame
    ///   it had when it was last selected, so right after a switch the new tab may still report that
    ///   old frame. For a tabbed window, a vanished tab of the same app that is still open counts
    ///   even when the frames differ.
    public static func predecessor(pid: Int32, frame: CGRect, tabbed: Bool = false, among candidates: [Candidate],
                                   tolerance: CGFloat = 2) -> UInt32? {
        let sameApp = candidates.filter { $0.pid == pid && !$0.minimized }
        let inPlace = sameApp.first { candidate in
            close(candidate.lastFrame, frame, tolerance)
                // A tab that is still open stays behind its successor; a window that moved away
                // (parked, minimised into the Dock) is not a tab of this one.
                && candidate.currentFrame.map { close($0, frame, tolerance) } ?? true
        }
        if let inPlace { return inPlace.id }
        guard tabbed else { return nil }
        return sameApp.first { $0.currentFrame != nil }?.id
    }

    private static func close(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
