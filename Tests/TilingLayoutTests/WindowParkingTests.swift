import CoreGraphics
import TilingLayout
import XCTest

final class WindowParkingTests: XCTestCase {
    func testParkingRejectsCornersThatWouldExposeAWindowOnASecondMonitor() {
        let upper = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let lower = CGRect(x: -300, y: 800, width: 1800, height: 800)
        let size = CGSize(width: 850, height: 600)
        let corners = WindowParking.corners(for: size, of: [upper, lower])
        XCTAssertEqual(corners, [CGPoint(x: 1499, y: 1599), CGPoint(x: -1149, y: 1599)])
        XCTAssertFalse(WindowParking.isHidden(CGRect(x: 1199, y: 799, width: 850, height: 600), on: [upper, lower]))
    }
}
