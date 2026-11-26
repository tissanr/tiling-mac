import Foundation
import TilingLayout
@testable import TilingMac
import XCTest

final class SavedSessionTests: XCTestCase {
    func testRoundTripKeepsIndependentWindowPlacementsAndLayouts() throws {
        let left = SavedSession.Placement(workspace: 1, monitor: "left-monitor", order: 0)
        let right = SavedSession.Placement(workspace: 2, monitor: "right-monitor", order: 1)
        var layout = Layout()
        layout.mirror()
        layout.adjustMain(by: 5)
        let session = SavedSession(
            activeWorkspace: 2,
            layouts: [1: ["left-monitor": Layout()], 2: ["right-monitor": layout]],
            windows: [
                .init(app: "example.app", instance: "old-1", fingerprint: "one", placement: left,
                      hidden: .init(original: CGRect(x: 10, y: 30, width: 800, height: 500),
                                    parked: CGRect(x: 999, y: 999, width: 800, height: 500))),
                .init(app: "example.app", instance: "old-2", fingerprint: "two", placement: right),
            ],
            apps: ["example.app": right]
        )
        let restored = try JSONDecoder().decode(SavedSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(restored, session)
        XCTAssertEqual(restored.layouts[2]?["right-monitor"]?.side, .right)
        XCTAssertEqual(restored.layouts[2]?["right-monitor"]?.mainPercent, 65)
        XCTAssertEqual(restored.index(ofApp: "example.app", instance: "old-1", fingerprint: "two", excluding: []), 0)
        XCTAssertEqual(restored.index(ofApp: "example.app", instance: "new", fingerprint: "two", excluding: []), 1)
        XCTAssertNil(restored.index(ofApp: "example.app", instance: "new", fingerprint: "two", excluding: [1]))
    }
}
