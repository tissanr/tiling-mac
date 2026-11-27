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

    private func window(_ instance: String, _ fingerprint: String? = nil, app: String = "example.app") -> SavedSession.Window {
        .init(app: app, instance: instance, fingerprint: fingerprint,
              placement: .init(workspace: 4, monitor: "m", order: 0))
    }

    func testFingerprintOnlyMatchesWindowsOfAnEarlierRun() {
        let session = SavedSession(windows: [window("10:100:5", "zsh"), window("20:200:7", "zsh")])
        // A new window in the same run of the app is new, even with the title of a closed window.
        XCTAssertNil(session.index(ofApp: "example.app", instance: "20:200:8", fingerprint: "zsh", excluding: [0]))
        XCTAssertEqual(session.index(ofApp: "example.app", instance: "20:200:8", fingerprint: "zsh", excluding: []), 0)
        // After a relaunch, the window comes back under a new process.
        XCTAssertEqual(session.index(ofApp: "example.app", instance: "30:300:1", fingerprint: "zsh", excluding: []), 1)
    }

    func testPruningRemovesClosedWindowsAndCapsDormantEntries() {
        var session = SavedSession(windows: [
            window("a"), window("b"), window("c"), window("d"), window("x", app: "other.app"),
        ])
        let mapping = session.prune(closed: [1], live: [0], dormantLimit: 1)
        XCTAssertEqual(session.windows.map(\.instance), ["a", "d", "x"])
        XCTAssertEqual(mapping, [0: 0, 3: 1, 4: 2])
        XCTAssertNil(session.prune(closed: [], live: [0], dormantLimit: 1))
    }
}
