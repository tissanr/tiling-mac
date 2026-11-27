import CoreGraphics

public struct Layout: Codable, Equatable {
    public enum Side: String, CaseIterable, Codable {
        case left, top, right, bottom

        var isHorizontal: Bool { self == .left || self == .right }
        var isLeading: Bool { self == .left || self == .top }
    }

    public private(set) var side = Side.left
    public private(set) var mainPercent = 60
    private let gap: CGFloat = 8
    private enum CodingKeys: String, CodingKey { case side, mainPercent }

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        side = try container.decodeIfPresent(Side.self, forKey: .side) ?? .left
        let percent = try container.decodeIfPresent(Int.self, forKey: .mainPercent) ?? 60
        mainPercent = min(90, max(10, percent))
    }

    public mutating func adjustMain(by points: Int) {
        mainPercent = min(90, max(10, mainPercent + points))
    }

    public mutating func rotate() {
        let sides = Side.allCases
        let index = sides.firstIndex(of: side)!
        side = sides[(index + 1) % sides.count]
    }

    public mutating func mirror() {
        switch side {
        case .left: side = .right
        case .right: side = .left
        case .top: side = .bottom
        case .bottom: side = .top
        }
    }

    // Frames use the same top-left origin as macOS Accessibility.
    public func frames(count: Int, in visibleFrame: CGRect) -> [CGRect] {
        guard count > 0, visibleFrame.width > 0, visibleFrame.height > 0 else { return [] }
        let inset = min(gap, min(visibleFrame.width, visibleFrame.height) / 4)
        let area = visibleFrame.insetBy(dx: inset, dy: inset)
        guard count > 1 else { return [area] }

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
}
