import CoreGraphics
import Foundation
import TilingLayout
import XCTest

final class LayoutTests: XCTestCase {
    private let screen = CGRect(x: -1200, y: -200, width: 1024, height: 824)

    func testDefaultLayoutAndEqualStack() {
        let frames = Layout().frames(count: 3, in: screen)
        XCTAssertEqual(frames, [
            CGRect(x: -1192, y: -192, width: 600, height: 808),
            CGRect(x: -584, y: -192, width: 400, height: 400),
            CGRect(x: -584, y: 216, width: 400, height: 400),
        ])
    }

    func testClockwiseRotationChangesSplitAxis() {
        var layout = Layout()
        let original = layout.frames(count: 3, in: screen)

        layout.rotate()
        let top = layout.frames(count: 3, in: screen)
        XCTAssertEqual(top[0], CGRect(x: -1192, y: -192, width: 1008, height: 480))
        XCTAssertEqual(top[1], CGRect(x: -1192, y: 296, width: 500, height: 320))
        XCTAssertEqual(top[2].minX, top[1].maxX + 8)

        layout.rotate()
        let right = layout.frames(count: 3, in: screen)
        XCTAssertEqual(right[0].minX, right[1].maxX + 8)
        XCTAssertEqual(right[0].width, original[0].width)

        layout.rotate()
        let bottom = layout.frames(count: 3, in: screen)
        XCTAssertEqual(bottom[0].minY, bottom[1].maxY + 8)
        XCTAssertEqual(bottom[0].height, top[0].height)

        layout.rotate()
        XCTAssertEqual(layout.frames(count: 3, in: screen), original)
    }

    func testRatioStepsAndLimits() {
        var layout = Layout()
        layout.adjustMain(by: -5)
        XCTAssertEqual(layout.frames(count: 2, in: screen)[0].width, 550)
        layout.adjustMain(by: 100)
        XCTAssertEqual(layout.mainPercent, 90)
        layout.adjustMain(by: -100)
        XCTAssertEqual(layout.mainPercent, 10)
    }

    func testMirroringMovesTheMainAndStackWithoutChangingTheirSizes() {
        var layout = Layout()
        layout.adjustMain(by: 5)
        let left = layout.frames(count: 3, in: screen)
        layout.mirror()
        let right = layout.frames(count: 3, in: screen)
        XCTAssertEqual(right.map(\.size), left.map(\.size))
        XCTAssertEqual(right[0].maxX, left[1].maxX)
        XCTAssertEqual(right[1].minX, left[0].minX)
        XCTAssertEqual(right.map(\.minY), left.map(\.minY))
        layout.mirror()
        XCTAssertEqual(layout.frames(count: 3, in: screen), left)

        layout.rotate()
        let top = layout.frames(count: 3, in: screen)
        layout.mirror()
        let bottom = layout.frames(count: 3, in: screen)
        XCTAssertEqual(bottom.map(\.size), top.map(\.size))
        XCTAssertEqual(bottom[0].maxY, top[1].maxY)
        XCTAssertEqual(bottom[1].minY, top[0].minY)
        XCTAssertEqual(bottom.map(\.minX), top.map(\.minX))
    }

    func testSingleWindowFillsTheWorkAreaWithMargins() {
        var layout = Layout()
        layout.rotate()
        XCTAssertEqual(layout.frames(count: 0, in: screen), [])
        XCTAssertEqual(layout.frames(count: 1, in: screen), [screen.insetBy(dx: 8, dy: 8)])
    }

    func testDecodingClampsTheMainRatio() throws {
        let decode = { (json: String) in try JSONDecoder().decode(Layout.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":150}"#).mainPercent, 90)
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":0}"#).mainPercent, 10)
        XCTAssertEqual(try decode(#"{"side":"top","mainPercent":0}"#).side, .top)
        XCTAssertEqual(try decode("{}"), Layout())
    }
}
