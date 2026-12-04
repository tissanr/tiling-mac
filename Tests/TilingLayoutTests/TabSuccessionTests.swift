import CoreGraphics
import TilingLayout
import XCTest

final class TabSuccessionTests: XCTestCase {
    private let frame = CGRect(x: 100, y: 50, width: 800, height: 600)

    func testHiddenTabInTheSameFrameIsThePredecessor() {
        let hidden = TabSuccession.Candidate(id: 7, pid: 42, lastFrame: frame, currentFrame: frame)
        XCTAssertEqual(TabSuccession.predecessor(pid: 42, frame: frame.offsetBy(dx: 1, dy: 0), among: [hidden]), 7)
    }

    func testClosedTabIsThePredecessor() {
        let closed = TabSuccession.Candidate(id: 7, pid: 42, lastFrame: frame, currentFrame: nil)
        XCTAssertEqual(TabSuccession.predecessor(pid: 42, frame: frame, among: [closed]), 7)
    }

    func testOtherAppsAndMovedWindowsAreNotTabs() {
        let otherApp = TabSuccession.Candidate(id: 1, pid: 43, lastFrame: frame, currentFrame: frame)
        let parked = TabSuccession.Candidate(id: 2, pid: 42, lastFrame: frame,
                                             currentFrame: CGRect(x: 3007, y: 1691, width: 800, height: 600))
        let elsewhere = TabSuccession.Candidate(id: 3, pid: 42, lastFrame: frame.offsetBy(dx: 400, dy: 0), currentFrame: nil)
        XCTAssertNil(TabSuccession.predecessor(pid: 42, frame: frame, among: [otherApp, parked, elsewhere]))
    }

    func testTabbedWindowReplacesAnOpenTabEvenWithAStaleFrame() {
        // The tab that is now selected still reports where the window was when it was last selected.
        let stale = frame.offsetBy(dx: 900, dy: 0)
        let hidden = TabSuccession.Candidate(id: 7, pid: 42, lastFrame: frame, currentFrame: frame)
        XCTAssertNil(TabSuccession.predecessor(pid: 42, frame: stale, among: [hidden]))
        XCTAssertEqual(TabSuccession.predecessor(pid: 42, frame: stale, tabbed: true, among: [hidden]), 7)
    }

    func testMinimizedAndClosedWindowsNeedTheSameFrame() {
        let stale = frame.offsetBy(dx: 900, dy: 0)
        let minimized = TabSuccession.Candidate(id: 1, pid: 42, lastFrame: frame, currentFrame: frame, minimized: true)
        let closed = TabSuccession.Candidate(id: 2, pid: 42, lastFrame: frame, currentFrame: nil)
        XCTAssertNil(TabSuccession.predecessor(pid: 42, frame: stale, tabbed: true, among: [minimized, closed]))
        XCTAssertNil(TabSuccession.predecessor(pid: 42, frame: frame, tabbed: true, among: [minimized]))
    }

    func testTabInPlaceWinsOverAStaleOne() {
        let elsewhere = TabSuccession.Candidate(id: 1, pid: 42, lastFrame: frame.offsetBy(dx: 900, dy: 0),
                                                currentFrame: frame.offsetBy(dx: 900, dy: 0))
        let inPlace = TabSuccession.Candidate(id: 2, pid: 42, lastFrame: frame, currentFrame: frame)
        XCTAssertEqual(TabSuccession.predecessor(pid: 42, frame: frame, tabbed: true, among: [elsewhere, inPlace]), 2)
    }
}
