import CoreGraphics

/// Native macOS tabs are separate windows that share one frame; only the selected tab is on screen.
/// Switching, opening or closing a tab therefore looks like one window vanishing and another
/// appearing in exactly the same place. This finds the vanished tab a newly visible window replaces.
public enum TabSuccession {
    public struct Candidate {
        public let id: UInt32
        public let pid: Int32
        /// Where the window was when it was last seen on screen.
        public let lastFrame: CGRect
        /// Where the window is now, or nil when it was closed.
        public let currentFrame: CGRect?

        public init(id: UInt32, pid: Int32, lastFrame: CGRect, currentFrame: CGRect?) {
            self.id = id
            self.pid = pid
            self.lastFrame = lastFrame
            self.currentFrame = currentFrame
        }
    }

    public static func predecessor(pid: Int32, frame: CGRect, among candidates: [Candidate],
                                   tolerance: CGFloat = 2) -> UInt32? {
        candidates.first { candidate in
            candidate.pid == pid && close(candidate.lastFrame, frame, tolerance)
                // A tab that is still open stays behind its successor; a window that moved away
                // (parked, minimised into the Dock) is not a tab of this one.
                && candidate.currentFrame.map { close($0, frame, tolerance) } ?? true
        }?.id
    }

    private static func close(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
