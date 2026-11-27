import TilingLayout
import XCTest

final class TileOrderTests: XCTestCase {
    func testRotationMakesTheSecondWindowMainAndMovesTheMainLast() {
        XCTAssertEqual(TileOrder.rotated([1, 2, 3, 4], isTiled: { _ in true }), [2, 3, 4, 1])
        XCTAssertEqual(TileOrder.rotated([1], isTiled: { _ in true }), [1])
        XCTAssertEqual(TileOrder.rotated([Int](), isTiled: { _ in true }), [])
    }

    func testRotationKeepsFloatingWindowsInPlace() {
        XCTAssertEqual(TileOrder.rotated([1, 9, 2, 3], isTiled: { $0 != 9 }), [2, 9, 3, 1])
    }

    func testMovingSwapsWithTheTiledNeighborAndStopsAtTheEnds() {
        XCTAssertEqual(TileOrder.moved(3, by: -1, in: [1, 2, 3], isTiled: { _ in true }), [1, 3, 2])
        XCTAssertEqual(TileOrder.moved(1, by: 1, in: [1, 9, 2], isTiled: { $0 != 9 }), [2, 9, 1])
        XCTAssertNil(TileOrder.moved(1, by: -1, in: [1, 2], isTiled: { _ in true }))
        XCTAssertNil(TileOrder.moved(2, by: 1, in: [1, 2], isTiled: { _ in true }))
        XCTAssertNil(TileOrder.moved(9, by: 1, in: [9, 1], isTiled: { $0 != 9 }))
    }
}
