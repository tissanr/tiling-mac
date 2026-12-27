import CoreGraphics

public enum WindowParking {
    public static func corners(for size: CGSize, of screens: [CGRect]) -> [CGPoint] {
        screens.flatMap { screen in
            [CGPoint(x: screen.maxX - 1, y: screen.maxY - 1),
             CGPoint(x: screen.minX - size.width + 1, y: screen.maxY - 1)]
        }.filter { isHidden(CGRect(origin: $0, size: size), on: screens) }
    }

    public static func isHidden(_ frame: CGRect, on screens: [CGRect]) -> Bool {
        screens.allSatisfy {
            let overlap = frame.intersection($0)
            return overlap.isNull || min(overlap.width, overlap.height) <= 2
        }
    }

    /// Where a parked window goes when it is shown again on the screen with `bounds`: back to its old
    /// place, or to the centre when that place is on another screen or is itself a hidden corner.
    /// The corners lie just inside a screen, so being inside `bounds` is not enough.
    public static func restoredOrigin(of frame: CGRect, bounds: CGRect, workArea: CGRect, screens: [CGRect]) -> CGPoint {
        if bounds.contains(frame.origin), !isHidden(frame, on: screens) { return frame.origin }
        return CGPoint(x: max(workArea.minX, workArea.midX - frame.width / 2),
                       y: max(workArea.minY, workArea.midY - frame.height / 2))
    }
}
