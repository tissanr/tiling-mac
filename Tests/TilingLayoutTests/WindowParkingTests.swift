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

    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let workArea = CGRect(x: 0, y: 33, width: 1512, height: 949)

    func testRestoringKeepsAVisiblePosition() {
        let frame = CGRect(x: 757, y: 36, width: 752, height: 943)
        XCTAssertEqual(WindowParking.restoredOrigin(of: frame, bounds: screen, workArea: workArea, screens: [screen]), frame.origin)
    }

    /// The hidden corner lies just inside the screen. When it was recorded as the window's own place,
    /// restoring moved the window back into the corner, so it never came back.
    func testRestoringAWindowRecordedInTheHiddenCornerBringsItOnScreen() {
        let frame = CGRect(x: 1511, y: 930, width: 902, height: 943)
        XCTAssertTrue(WindowParking.isHidden(frame, on: [screen]))
        let origin = WindowParking.restoredOrigin(of: frame, bounds: screen, workArea: workArea, screens: [screen])
        XCTAssertFalse(WindowParking.isHidden(CGRect(origin: origin, size: frame.size), on: [screen]))
        XCTAssertTrue(workArea.contains(origin))
    }

    func testRestoringFromADisconnectedMonitorCentresTheWindow() {
        let frame = CGRect(x: 2000, y: 100, width: 800, height: 600)
        XCTAssertEqual(WindowParking.restoredOrigin(of: frame, bounds: screen, workArea: workArea, screens: [screen]),
                       CGPoint(x: 356, y: 207.5))
    }
}
