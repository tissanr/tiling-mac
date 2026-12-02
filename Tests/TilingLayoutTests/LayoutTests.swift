import CoreGraphics
import Foundation
import TilingLayout
import XCTest

final class LayoutTests: XCTestCase {
    private let screen = CGRect(x: -1200, y: -200, width: 1024, height: 824)

    func testDefaultLayoutAndEqualStack() {
        let frames = Layout().frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(frames, [
            CGRect(x: -1192, y: -192, width: 600, height: 808),
            CGRect(x: -584, y: -192, width: 400, height: 400),
            CGRect(x: -584, y: 216, width: 400, height: 400),
        ])
    }

    func testClockwiseRotationChangesSplitAxis() {
        var layout = Layout()
        let original = layout.frames(count: 3, in: screen, gap: 8)

        layout.rotate()
        let top = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(top[0], CGRect(x: -1192, y: -192, width: 1008, height: 480))
        XCTAssertEqual(top[1], CGRect(x: -1192, y: 296, width: 500, height: 320))
        XCTAssertEqual(top[2].minX, top[1].maxX + 8)

        layout.rotate()
        let right = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(right[0].minX, right[1].maxX + 8)
        XCTAssertEqual(right[0].width, original[0].width)

        layout.rotate()
        let bottom = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(bottom[0].minY, bottom[1].maxY + 8)
        XCTAssertEqual(bottom[0].height, top[0].height)

        layout.rotate()
        XCTAssertEqual(layout.frames(count: 3, in: screen, gap: 8), original)
    }

    func testRatioStepsAndLimits() {
        var layout = Layout()
        layout.adjustMain(by: -5)
        XCTAssertEqual(layout.frames(count: 2, in: screen, gap: 8)[0].width, 550)
        layout.adjustMain(by: 100)
        XCTAssertEqual(layout.mainPercent, 90)
        layout.adjustMain(by: -100)
        XCTAssertEqual(layout.mainPercent, 10)
    }

    func testMirroringMovesTheMainAndStackWithoutChangingTheirSizes() {
        var layout = Layout()
        layout.adjustMain(by: 5)
        let left = layout.frames(count: 3, in: screen, gap: 8)
        layout.mirror()
        let right = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(right.map(\.size), left.map(\.size))
        XCTAssertEqual(right[0].maxX, left[1].maxX)
        XCTAssertEqual(right[1].minX, left[0].minX)
        XCTAssertEqual(right.map(\.minY), left.map(\.minY))
        layout.mirror()
        XCTAssertEqual(layout.frames(count: 3, in: screen, gap: 8), left)

        layout.rotate()
        let top = layout.frames(count: 3, in: screen, gap: 8)
        layout.mirror()
        let bottom = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(bottom.map(\.size), top.map(\.size))
        XCTAssertEqual(bottom[0].maxY, top[1].maxY)
        XCTAssertEqual(bottom[1].minY, top[0].minY)
        XCTAssertEqual(bottom.map(\.minX), top.map(\.minX))
    }

    func testSingleWindowFillsTheWorkAreaWithMargins() {
        var layout = Layout()
        layout.rotate()
        XCTAssertEqual(layout.frames(count: 0, in: screen, gap: 8), [])
        XCTAssertEqual(layout.frames(count: 1, in: screen, gap: 8), [screen.insetBy(dx: 8, dy: 8)])
    }

    func testGapIsConfigurable() {
        let layout = Layout()
        XCTAssertEqual(layout.frames(count: 1, in: screen, gap: 0), [screen])
        XCTAssertEqual(layout.frames(count: 1, in: screen, gap: 20), [screen.insetBy(dx: 20, dy: 20)])

        let frames = layout.frames(count: 3, in: screen, gap: 20)
        XCTAssertEqual(frames[1].minX - frames[0].maxX, 20, accuracy: 0.001)
        XCTAssertEqual(frames[2].minY - frames[1].maxY, 20, accuracy: 0.001)
        XCTAssertEqual(frames[0].minX - screen.minX, 20, accuracy: 0.001)
    }

    func testDefaultGapIsSevenPoints() {
        XCTAssertEqual(Layout().frames(count: 1, in: screen), [screen.insetBy(dx: 7, dy: 7)])
    }

    func testGapIsClampedToItsRange() {
        let layout = Layout()
        XCTAssertEqual(layout.frames(count: 2, in: screen, gap: -5), layout.frames(count: 2, in: screen, gap: 0))
        XCTAssertEqual(layout.frames(count: 2, in: screen, gap: 500), layout.frames(count: 2, in: screen, gap: 64))
    }

    func testThreeColumnsCentreTheMainWindow() {
        var layout = Layout()
        layout.cycleKind()
        XCTAssertEqual(layout.kind, .threeColumns)
        // Work area 1008 wide after the 8 pt margin, two 8 pt column gaps: 992 usable, 60 % main.
        let frames = layout.frames(count: 3, in: screen, gap: 8)
        XCTAssertEqual(frames.count, 3)
        let (main, left, right) = (frames[0], frames[1], frames[2])
        XCTAssertEqual(main.width, 595.2, accuracy: 0.001)
        XCTAssertEqual(left.width, 198.4, accuracy: 0.001)
        XCTAssertEqual(right.width, 198.4, accuracy: 0.001)
        XCTAssertEqual(left.minX, screen.minX + 8, accuracy: 0.001)
        XCTAssertEqual(main.minX - left.maxX, 8, accuracy: 0.001)
        XCTAssertEqual(right.minX - main.maxX, 8, accuracy: 0.001)
        XCTAssertEqual(right.maxX, screen.maxX - 8, accuracy: 0.001)
        XCTAssertEqual(Set(frames.map(\.height)), [808])
    }

    func testThreeColumnsSplitTheOtherWindowsLeftFirst() {
        var layout = Layout()
        layout.cycleKind()
        let frames = layout.frames(count: 6, in: screen, gap: 8)
        let main = frames[0]
        let left = frames[1...3], right = frames[4...5]
        XCTAssertTrue(left.allSatisfy { $0.maxX < main.minX })
        XCTAssertTrue(right.allSatisfy { $0.minX > main.maxX })
        XCTAssertEqual(left.map(\.minY), left.map(\.minY).sorted())
        XCTAssertEqual(left.last!.maxY, main.maxY, accuracy: 0.001)
        XCTAssertEqual(right.last!.maxY, main.maxY, accuracy: 0.001)
    }

    func testThreeColumnsWithTwoWindowsFallBackToTheStack() {
        var layout = Layout()
        let stack = layout.frames(count: 2, in: screen, gap: 8)
        layout.cycleKind()
        XCTAssertEqual(layout.frames(count: 2, in: screen, gap: 8), stack)
        XCTAssertEqual(layout.frames(count: 1, in: screen, gap: 8), [screen.insetBy(dx: 8, dy: 8)])
        layout.cycleKind()
        XCTAssertEqual(layout.kind, .threeColumnsWithSecondBelow)
        layout.cycleKind()
        XCTAssertEqual(layout.kind, .stack)
    }

    func testTurningMovesTheMainColumnInThreeColumns() {
        var layout = Layout()
        layout.cycleKind()
        let middle = layout.frames(count: 4, in: screen, gap: 8)
        layout.rotate()
        XCTAssertEqual(layout.mainColumn, .right)
        let right = layout.frames(count: 4, in: screen, gap: 8)
        XCTAssertEqual(right[0].maxX, screen.maxX - 8, accuracy: 0.001)
        XCTAssertEqual(right[0].width, middle[0].width, accuracy: 0.001)
        // The column next to the main window fills first.
        XCTAssertLessThan(right[1].minX, right[0].minX)
        XCTAssertGreaterThan(right[1].minX, right[3].minX)
        layout.rotate()
        XCTAssertEqual(layout.mainColumn, .left)
        let left = layout.frames(count: 4, in: screen, gap: 8)
        XCTAssertEqual(left[0].minX, screen.minX + 8, accuracy: 0.001)
        XCTAssertEqual(left.map(\.minX).map { $0 - screen.minX }, right.map(\.maxX).map { screen.maxX - $0 }.map { $0 })
        layout.rotate()
        XCTAssertEqual(layout.frames(count: 4, in: screen, gap: 8), middle)
        XCTAssertEqual(layout.side, .left, "Turning three columns leaves the stack alone")
    }

    func testSecondWindowSitsBelowTheMainWindow() {
        var layout = Layout()
        layout.cycleKind()
        let plain = layout.frames(count: 4, in: screen, gap: 8)
        layout.cycleKind()
        let frames = layout.frames(count: 4, in: screen, gap: 8)
        let (main, second) = (frames[0], frames[1])
        XCTAssertEqual(main.minX, plain[0].minX, accuracy: 0.001)
        XCTAssertEqual(second.minX, main.minX, accuracy: 0.001)
        XCTAssertEqual(second.width, main.width, accuracy: 0.001)
        XCTAssertEqual(second.minY - main.maxY, 8, accuracy: 0.001)
        XCTAssertEqual(second.maxY, plain[0].maxY, accuracy: 0.001)
        XCTAssertEqual(second.height, (808 - 8) * 0.3, accuracy: 0.001)
        // Windows 3 and 4 fill the left and right column.
        XCTAssertLessThan(frames[2].maxX, main.minX)
        XCTAssertGreaterThan(frames[3].minX, main.maxX)
        XCTAssertEqual(frames[2].height, 808, accuracy: 0.001)

        // With three windows a side column would stay empty, so it stays plain three columns.
        var plainLayout = Layout()
        plainLayout.cycleKind()
        XCTAssertEqual(layout.frames(count: 3, in: screen, gap: 8), plainLayout.frames(count: 3, in: screen, gap: 8))
    }

    func testMirroringSwapsTheOuterColumns() {
        var layout = Layout()
        layout.cycleKind()
        layout.mirror()
        XCTAssertEqual(layout.mainColumn, .middle)
        layout.rotate()
        layout.mirror()
        XCTAssertEqual(layout.mainColumn, .left)
        layout.mirror()
        XCTAssertEqual(layout.mainColumn, .right)
    }

    func testKindSurvivesCodingAndOldDataDecodesAsStack() throws {
        var layout = Layout()
        layout.cycleKind()
        layout.rotate()
        let decoded = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded, layout)
        let old = try JSONDecoder().decode(Layout.self, from: Data(#"{"side":"right","mainPercent":55}"#.utf8))
        XCTAssertEqual(old.kind, .stack)
        XCTAssertEqual(old.side, .right)
        XCTAssertEqual(old.mainColumn, .middle)
    }

    func testDecodingClampsTheMainRatio() throws {
        let decode = { (json: String) in try JSONDecoder().decode(Layout.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":150}"#).mainPercent, 90)
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":0}"#).mainPercent, 10)
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":0}"#).side, .top)
        XCTAssertEqual(try decode("{}"), Layout())
    }
}
