import TilingLayout
import XCTest

final class ScanHistoryTests: XCTestCase {
    func testReturnsThePreviousScan() {
        var scans = ScanHistory()
        XCTAssertEqual(scans.record(["a", "b"]), [])
        XCTAssertEqual(scans.record(["b"]), ["a", "b"])
    }

    /// Pausing shows the windows of every workspace. On resume they have to count as reappeared, or
    /// they all stay on the active workspace and lose their own.
    func testAfterAPauseEveryWindowCountsAsReappeared() {
        var scans = ScanHistory()
        _ = scans.record(["active", "parked"])
        scans.pause()
        XCTAssertEqual(scans.record(["active", "parked"]), [])
    }
}
