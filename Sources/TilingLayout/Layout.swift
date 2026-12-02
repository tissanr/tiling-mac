import CoreGraphics

public struct Layout: Codable, Equatable {
    public enum Side: String, CaseIterable, Codable {
        case left, top, right, bottom

        var isHorizontal: Bool { self == .left || self == .right }
        var isLeading: Bool { self == .left || self == .top }
    }

    /// Arrangement styles, named after their counterparts in common tiling window managers.
    public enum Kind: String, CaseIterable, Codable {
        /// Main window on one side, the others stacked beside it (rivertile, xmonad `Tall`).
        case stack
        /// Main window in one of three columns, the others split across the other two
        /// (xmonad `ThreeCol`/`ThreeColMid`, Amethyst `3Column Left/Middle/Right`, dwm `centeredmaster`).
        case threeColumns
        /// Three columns with the second window as a short, wide tile below the main window.
        case threeColumnsWithSecondBelow

        public var isThreeColumns: Bool { self != .stack }
    }

    /// Height of the second window below the main window, in percent of the column.
    public static let secondBelowPercent = 30

    /// Where the main window sits in the three-column layout.
    public enum Column: String, CaseIterable, Codable {
        case left, middle, right
    }

    public private(set) var kind = Kind.stack
    public private(set) var side = Side.left
    public private(set) var mainColumn = Column.middle
    public private(set) var mainPercent = 60
    /// Space in points between windows and to the edge of the work area.
    public static let defaultGap: CGFloat = 7
    public static let gapRange: ClosedRange<CGFloat> = 0...64
    private enum CodingKeys: String, CodingKey { case kind, side, mainColumn, mainPercent }

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? container.decodeIfPresent(Kind.self, forKey: .kind)) ?? .stack
        side = try container.decodeIfPresent(Side.self, forKey: .side) ?? .left
        mainColumn = (try? container.decodeIfPresent(Column.self, forKey: .mainColumn)) ?? .middle
        let percent = try container.decodeIfPresent(Int.self, forKey: .mainPercent) ?? 60
        mainPercent = min(90, max(10, percent))
    }

    public mutating func adjustMain(by points: Int) {
        mainPercent = min(90, max(10, mainPercent + points))
    }

    public mutating func cycleKind() {
        let kinds = Kind.allCases
        kind = kinds[(kinds.firstIndex(of: kind)! + 1) % kinds.count]
    }

    /// Turns the stack clockwise (left, top, right, bottom); in three columns it moves the
    /// main column one step to the right (left, middle, right).
    public mutating func rotate() {
        if kind.isThreeColumns {
            let columns = Column.allCases
            mainColumn = columns[(columns.firstIndex(of: mainColumn)! + 1) % columns.count]
            return
        }
        let sides = Side.allCases
        let index = sides.firstIndex(of: side)!
        side = sides[(index + 1) % sides.count]
    }

    public mutating func mirror() {
        if kind.isThreeColumns {
            mainColumn = mainColumn == .left ? .right : mainColumn == .right ? .left : .middle
            return
        }
        switch side {
        case .left: side = .right
        case .right: side = .left
        case .top: side = .bottom
        case .bottom: side = .top
        }
    }

    // Frames use the same top-left origin as macOS Accessibility.
    public func frames(count: Int, in visibleFrame: CGRect, gap: CGFloat = Layout.defaultGap) -> [CGRect] {
        guard count > 0, visibleFrame.width > 0, visibleFrame.height > 0 else { return [] }
        let gap = min(Self.gapRange.upperBound, max(Self.gapRange.lowerBound, gap))
        let inset = min(gap, min(visibleFrame.width, visibleFrame.height) / 4)
        let area = visibleFrame.insetBy(dx: inset, dy: inset)
        guard count > 1 else { return [area] }
        // With only two windows a third column would stay empty, so fall back to the stack.
        if kind.isThreeColumns, count > 2 { return threeColumnFrames(count: count, in: area, gap: gap) }

        let horizontal = side.isHorizontal
        let splitLength = horizontal ? area.width : area.height
        let splitGap = min(gap, splitLength / 4)
        let usableLength = splitLength - splitGap
        let mainLength = usableLength * CGFloat(mainPercent) / 100
        let stackLength = usableLength - mainLength
        let mainOffset = side.isLeading ? 0 : stackLength + splitGap
        let stackOffset = side.isLeading ? mainLength + splitGap : 0

        let main = horizontal
            ? CGRect(x: area.minX + mainOffset, y: area.minY, width: mainLength, height: area.height)
            : CGRect(x: area.minX, y: area.minY + mainOffset, width: area.width, height: mainLength)

        let stackCount = count - 1
        let crossLength = horizontal ? area.height : area.width
        let stackGap = min(gap, crossLength / (2 * CGFloat(stackCount)))
        let tileLength = (crossLength - stackGap * CGFloat(stackCount - 1)) / CGFloat(stackCount)
        let stack = (0..<stackCount).map { index in
            let offset = CGFloat(index) * (tileLength + stackGap)
            return horizontal
                ? CGRect(x: area.minX + stackOffset, y: area.minY + offset, width: stackLength, height: tileLength)
                : CGRect(x: area.minX + offset, y: area.minY + stackOffset, width: tileLength, height: stackLength)
        }

        return [main] + stack
    }

    private func threeColumnFrames(count: Int, in area: CGRect, gap: CGFloat) -> [CGRect] {
        let columnGap = min(gap, area.width / 8)
        let usable = area.width - 2 * columnGap
        let mainWidth = usable * CGFloat(mainPercent) / 100
        let sideWidth = (usable - mainWidth) / 2
        let widths: [CGFloat]
        let mainSlot: Int
        // Stack columns in fill order: the first half of the other windows goes into the first one.
        let stackSlots: [Int]
        switch mainColumn {
        case .left: (mainSlot, stackSlots) = (0, [1, 2])
        case .middle: (mainSlot, stackSlots) = (1, [0, 2])
        case .right: (mainSlot, stackSlots) = (2, [1, 0])
        }
        widths = (0..<3).map { $0 == mainSlot ? mainWidth : sideWidth }
        let xs = [area.minX, area.minX + widths[0] + columnGap, area.minX + widths[0] + widths[1] + 2 * columnGap]
        var main = CGRect(x: xs[mainSlot], y: area.minY, width: mainWidth, height: area.height)
        var below: [CGRect] = []
        // The second window only moves below the main one when the side columns still get a window each.
        if kind == .threeColumnsWithSecondBelow, count > 3 {
            let rowGap = min(gap, area.height / 4)
            let usableHeight = area.height - rowGap
            let belowHeight = usableHeight * CGFloat(Self.secondBelowPercent) / 100
            main.size.height = usableHeight - belowHeight
            below = [CGRect(x: main.minX, y: main.maxY + rowGap, width: mainWidth, height: belowHeight)]
        }

        let others = count - 1 - below.count
        let firstCount = (others + 1) / 2
        let first = column(firstCount, x: xs[stackSlots[0]], width: sideWidth, in: area, gap: gap)
        let second = column(others - firstCount, x: xs[stackSlots[1]], width: sideWidth, in: area, gap: gap)
        return [main] + below + first + second
    }

    private func column(_ count: Int, x: CGFloat, width: CGFloat, in area: CGRect, gap: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let rowGap = min(gap, area.height / (2 * CGFloat(count)))
        let height = (area.height - rowGap * CGFloat(count - 1)) / CGFloat(count)
        return (0..<count).map { index in
            CGRect(x: x, y: area.minY + CGFloat(index) * (height + rowGap), width: width, height: height)
        }
    }
}
