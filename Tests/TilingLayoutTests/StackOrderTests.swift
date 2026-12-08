import TilingLayout
import XCTest

final class StackOrderTests: XCTestCase {
    private func merged(
        _ previous: [Int], present: Set<Int>, held: Set<Int> = [], arrivals: [(Int, Int?)] = []
    ) -> [Int] {
        StackOrder.merged(
            previous: previous, present: present.contains, held: held.contains,
            arrivals: arrivals.map { StackOrder.Arrival(id: $0.0, rank: $0.1) }
        )
    }

    func testAWindowThatIsBrieflyMissingKeepsItsPlace() {
        XCTAssertEqual(merged([1, 2, 3, 4], present: [1, 3, 4], held: [2]), [1, 2, 3, 4])
    }

    func testAWindowThatIsGoneLeavesTheOrder() {
        XCTAssertEqual(merged([1, 2, 3, 4], present: [1, 3, 4]), [1, 3, 4])
    }

    func testAWindowThatComesBackReturnsToItsOldPlace() {
        // Before the fix, window 2 went to the end after a single missed scan.
        XCTAssertEqual(merged([1, 3, 4], present: [1, 2, 3, 4], arrivals: [(2, 1)]), [1, 2, 3, 4])
    }

    func testWindowsReturningInStagesEndUpInTheirSavedOrder() {
        // After a workspace switch the windows come back one after another.
        var order = merged([], present: [3], arrivals: [(3, 2)])
        XCTAssertEqual(order, [3])
        order = merged(order, present: [1, 3], arrivals: [(1, 0)])
        XCTAssertEqual(order, [1, 3])
        order = merged(order, present: [1, 3, 4, 2], arrivals: [(4, 3), (2, 1)])
        XCTAssertEqual(order, [1, 2, 3, 4])
    }

    func testANewWindowGoesToTheEnd() {
        XCTAssertEqual(merged([1, 2], present: [1, 2, 9], arrivals: [(9, nil)]), [1, 2, 9])
    }

    func testARankBeyondTheEndAppends() {
        XCTAssertEqual(merged([1, 2], present: [1, 2, 5], arrivals: [(5, 7)]), [1, 2, 5])
    }
}
