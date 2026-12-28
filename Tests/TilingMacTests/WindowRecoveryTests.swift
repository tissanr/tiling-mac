import AppKit
import ApplicationServices
@testable import TilingMac
import TilingLayout
import XCTest

/// Moves a real window of a helper process through the Accessibility API.
/// The helper has no Dock icon, so a TilingMac that is running at the same time leaves it alone.
final class WindowRecoveryTests: XCTestCase {
    private var helper: Process!
    private var window: ManagedWindow!
    private var displays: [Display] = []

    override func setUpWithError() throws {
        try XCTSkipUnless(AXIsProcessTrusted(), "Needs Accessibility access")
        displays = Display.connected()
        try XCTSkipIf(displays.isEmpty, "Needs a display")
        let script = """
        ObjC.import('Cocoa');
        const app = $.NSApplication.sharedApplication;
        app.setActivationPolicy(1);
        const window = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(200, 200, 320, 200), 15, 2, false);
        window.title = 'TilingMac test window';
        window.orderFrontRegardless;
        app.run;
        """
        helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        helper.arguments = ["-l", "JavaScript", "-e", script]
        try helper.run()
        let pid = helper.processIdentifier
        let application = AXUIElementCreateApplication(pid)
        let deadline = Date().addingTimeInterval(8)
        while window == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
                  let element = (value as? [AXUIElement])?.first,
                  let app = NSRunningApplication(processIdentifier: pid) else { continue }
            let frame = CGRect(x: displays[0].workArea.minX + 100, y: displays[0].workArea.minY + 100, width: 320, height: 232)
            window = ManagedWindow(id: 1, app: app, element: element, displayID: displays[0].id, frame: frame)
        }
        XCTAssertNotNil(window, "The helper window did not appear")
        if window == nil { throw XCTSkip("No helper window") }
    }

    override func tearDown() {
        if let helper, helper.isRunning {
            kill(helper.processIdentifier, SIGCONT)
            helper.terminate()
        }
        window = nil
    }

    private var origin: CGPoint {
        var value: CFTypeRef?
        var point = CGPoint.zero
        if AXUIElementCopyAttributeValue(window.element, kAXPositionAttribute as CFString, &value) == .success, let value {
            AXValueGetValue(value as! AXValue, .cgPoint, &point)
        }
        return point
    }

    private var isHidden: Bool {
        WindowParking.isHidden(CGRect(origin: origin, size: window.frame.size), on: displays.map(\.bounds))
    }

    func testAParkedWindowReturnsToItsPlace() throws {
        let entry = try XCTUnwrap(window.park(on: displays))
        XCTAssertTrue(isHidden)
        XCTAssertTrue(entry.restore(on: displays, preferred: displays[0].persistentID))
        XCTAssertEqual(origin, window.frame.origin)
    }

    func testAWindowParkedTwiceComesBackOnScreen() throws {
        let first = try XCTUnwrap(window.park(on: displays))
        let second = try XCTUnwrap(window.at(first.hiddenFrame).park(on: displays))
        XCTAssertTrue(isHidden)
        XCTAssertTrue(second.restore(on: displays, preferred: displays[0].persistentID))
        XCTAssertFalse(isHidden)
    }

    func testAFrozenAppIsNoticedAndUsableAgainAfterwards() throws {
        let pid = helper.processIdentifier
        XCTAssertTrue(Windows.answers(pid, within: 1))
        kill(pid, SIGSTOP)
        XCTAssertFalse(Windows.answers(pid, within: 0.3))
        kill(pid, SIGCONT)
        XCTAssertTrue(Windows.answers(pid, within: 2))
        let entry = try XCTUnwrap(window.park(on: displays))
        XCTAssertTrue(entry.restore(on: displays, preferred: nil))
        XCTAssertFalse(isHidden)
    }

    func testAFrozenAppCanBeForcedToQuit() {
        kill(helper.processIdentifier, SIGSTOP)
        Windows.forceQuit(window.app)
        let deadline = Date().addingTimeInterval(3)
        while helper.isRunning, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertFalse(helper.isRunning)
    }
}
