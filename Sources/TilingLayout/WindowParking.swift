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
}
