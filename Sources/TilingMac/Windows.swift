import AppKit
import ApplicationServices
import CryptoKit
import OSLog
import TilingLayout

/// The window server number of an Accessibility window. Private, but stable for many years and used
/// by most window managers; without it, windows can only be matched by their frame.
@_silgen_name("_AXUIElementGetWindow")
private func axWindowNumber(_ element: AXUIElement, _ number: UnsafeMutablePointer<CGWindowID>) -> AXError

struct Display {
    let id: CGDirectDisplayID
    let persistentID: String
    let name: String
    let bounds: CGRect
    let workArea: CGRect

    static func connected() -> [Display] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let top = primary.frame.maxY
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let area = screen.visibleFrame
            let id = number.uint32Value
            let persistentID = CGDisplayCreateUUIDFromDisplayID(id).map {
                CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
            } ?? "\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id)):\(CGDisplaySerialNumber(id)):\(id)"
            return Display(
                id: id,
                persistentID: persistentID,
                name: screen.localizedName,
                bounds: CGDisplayBounds(number.uint32Value),
                workArea: CGRect(x: area.minX, y: top - area.maxY, width: area.width, height: area.height)
            )
        }
    }
}

struct ManagedWindow {
    let id: CGWindowID
    let app: NSRunningApplication
    let element: AXUIElement
    let displayID: CGDirectDisplayID
    let frame: CGRect

    var appKey: String? {
        app.bundleIdentifier?.lowercased() ?? app.bundleURL?.path
    }

    var instanceKey: String {
        "\(app.processIdentifier):\(app.launchDate?.timeIntervalSince1970 ?? 0):\(id)"
    }

    func fingerprint() -> String? {
        for attribute in [kAXDocumentAttribute, kAXTitleAttribute, kAXIdentifierAttribute] {
            guard let value = element.attribute(attribute) as? String, !value.isEmpty else { continue }
            let hash = SHA256.hash(data: Data("\(attribute):\(value)".utf8))
            return Data(hash).base64EncodedString()
        }
        return nil
    }

    var title: String? {
        element.attribute(kAXTitleAttribute) as? String
    }

    var isMinimized: Bool {
        element.attribute(kAXMinimizedAttribute) as? Bool == true
    }

    /// Shows a tab bar with at least two native tabs.
    var isTabbed: Bool {
        guard let children = element.attribute(kAXChildrenAttribute) as? [AXUIElement] else { return false }
        return children.contains { child in
            child.attribute(kAXRoleAttribute) as? String == kAXTabGroupRole
                && ((child.attribute(kAXTabsAttribute) as? [AXUIElement])?.count ?? 0) >= 2
        }
    }

    func relocated(to display: Display) -> ManagedWindow? {
        let area = display.workArea
        var point = CGPoint(x: max(area.minX, area.midX - frame.width / 2),
                            y: max(area.minY, area.midY - frame.height / 2))
        guard let value = AXValueCreate(.cgPoint, &point),
              AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) == .success
        else { return nil }
        let current = element.frame ?? CGRect(origin: point, size: frame.size)
        guard display.bounds.contains(CGPoint(x: current.midX, y: current.midY)) ||
                display.bounds.contains(current.origin) else {
            _ = setOrigin(frame.origin)
            return nil
        }
        return ManagedWindow(id: id, app: app, element: element, displayID: display.id, frame: current)
    }

    func matches(_ other: ManagedWindow) -> Bool {
        app.processIdentifier == other.app.processIdentifier
            && (id == other.id || CFEqual(element, other.element))
    }

    var exists: Bool {
        guard !app.isTerminated else { return false }
        guard isResponding else { return true }
        // A busy app answers with a timeout, which counts as still open.
        AXUIElementSetMessagingTimeout(element, 0.15)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        return result != .invalidUIElement
    }

    /// False when the app has not answered the last few scans. Its windows cannot be moved then.
    var isResponding: Bool {
        Windows.isResponding(app.processIdentifier)
    }

    func at(_ frame: CGRect) -> ManagedWindow {
        ManagedWindow(id: id, app: app, element: element, displayID: displayID, frame: frame)
    }

    func setOrigin(_ origin: CGPoint) -> Bool {
        var point = origin
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) == .success
    }

    func park(on displays: [Display]) -> ParkedWindow? {
        let original = frame
        let ordered = displays.filter { $0.id == displayID } + displays.filter { $0.id != displayID }
        let screens = ordered.map(\.bounds)
        let corners = WindowParking.corners(for: original.size, of: screens)
        let workCorners = WindowParking.corners(for: original.size, of: ordered.map(\.workArea))
            .filter { WindowParking.isHidden(CGRect(origin: $0, size: original.size), on: screens) }
        for position in corners + workCorners where setOrigin(position) {
            if let origin = element.origin {
                let actual = CGRect(origin: origin, size: original.size)
                guard WindowParking.isHidden(actual, on: screens) else { continue }
                return ParkedWindow(window: at(original), hiddenFrame: actual)
            }
        }
        _ = setOrigin(original.origin)
        return nil
    }

    func focus() {
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = app.activate(options: [])
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// Moves the window into `target`. Returns false when the app keeps the window larger than the tile.
    @discardableResult
    func move(to target: CGRect) -> Bool {
        guard !frame.isClose(to: target, tolerance: 1) else { return true }
        // Apps that size in steps (Terminal rounds to whole text lines) never reach the tile exactly.
        // Once such a window has settled for this tile, it is left alone until the tile or the window changes.
        if let settled = Self.settled[id], settled.target.isClose(to: target, tolerance: 1),
           frame.isClose(to: settled.result, tolerance: 1) {
            return true
        }
        var position = target.origin
        var size = target.size
        guard let axPosition = AXValueCreate(.cgPoint, &position),
              let axSize = AXValueCreate(.cgSize, &size) else { return true }

        // Electron/Chromium apps (e.g. Teams) silently ignore resizes while
        // AXEnhancedUserInterface is on, so switch it off for the duration of the move.
        let application = AXUIElementCreateApplication(app.processIdentifier)
        let enhanced = application.attribute(Self.enhancedUserInterface) as? Bool == true
        if enhanced {
            AXUIElementSetAttributeValue(application, Self.enhancedUserInterface as CFString, kCFBooleanFalse)
        }
        defer {
            if enhanced {
                AXUIElementSetAttributeValue(application, Self.enhancedUserInterface as CFString, kCFBooleanTrue)
            }
        }

        // Size, position, size: moving a full-height window down first pushes it past the bottom of the
        // screen, and macOS then keeps its height. Resizing again after the move covers windows that
        // could not grow before they were moved away from the screen edge.
        let resize = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, axSize)
        let first = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, axPosition)
        let second = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, axSize)
        guard var actual = element.frame else {
            Self.logger.error("\(self.label, privacy: .public): frame unreadable after moving")
            return true
        }
        // macOS ignores a smaller height while the window reaches past the bottom of the screen.
        // Lift it so its bottom edge sits where the tile ends, then resize and move it into place.
        if actual.height > target.height + 2 {
            var lifted = CGPoint(x: target.minX, y: target.maxY - actual.height)
            if let axLifted = AXValueCreate(.cgPoint, &lifted) {
                AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, axLifted)
                AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, axSize)
                AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, axPosition)
                actual = element.frame ?? actual
            }
        }
        if !actual.isClose(to: target, tolerance: 2) {
            Self.logger.notice("""
                \(self.label, privacy: .public): tile \(Self.describe(target), privacy: .public), \
                got \(Self.describe(actual), privacy: .public), before \(Self.describe(self.frame), privacy: .public), \
                AX size \(resize.rawValue, privacy: .public)/\(second.rawValue, privacy: .public), \
                position \(first.rawValue, privacy: .public), \
                size settable \(self.element.isSettable(kAXSizeAttribute), privacy: .public), \
                EnhancedUI \(enhanced, privacy: .public)
                """)
            // Some apps (e.g. Electron) apply a resize asynchronously; record where the window ends up.
            let element = element, label = label
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let later = element.frame else { return }
                Self.logger.notice("\(label, privacy: .public): after 0.5 s \(Self.describe(later), privacy: .public)")
            }
        }
        // Apps that size in steps (Terminal rounds to whole text lines) overshoot slightly.
        let fits = actual.width <= target.width + Self.stepTolerance && actual.height <= target.height + Self.stepTolerance
        if fits && actual.isClose(to: target, tolerance: Self.stepTolerance) {
            Self.settled[id] = (target, actual)
        } else {
            Self.settled[id] = nil
        }
        return fits
    }

    private static let enhancedUserInterface = "AXEnhancedUserInterface"
    private static let stepTolerance: CGFloat = 24
    /// The last tile of each window that the app could only approximate, and where the window ended up.
    private static var settled: [CGWindowID: (target: CGRect, result: CGRect)] = [:]

    /// Forgets windows that are no longer open.
    static func forgetSettled(keeping ids: Set<CGWindowID>) {
        settled = settled.filter { ids.contains($0.key) }
    }

    private static let logger = Logger(subsystem: "local.tilingmac.app", category: "Move")

    private var label: String {
        "\(app.localizedName ?? appKey ?? "?") #\(id)"
    }

    private static func describe(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))×\(Int(rect.height))"
    }
}

struct ParkedWindow {
    let window: ManagedWindow
    let hiddenFrame: CGRect

    func isStillHidden(_ current: ManagedWindow, on displays: [Display]) -> Bool {
        WindowParking.isHidden(current.frame, on: displays.map(\.bounds))
    }

    func restore(on displays: [Display], preferred: String?) -> Bool {
        guard let display = displays.first(where: { $0.persistentID == preferred })
            ?? displays.first(where: { $0.bounds.contains(window.frame.origin) })
            ?? displays.first else { return false }
        let screens = displays.map(\.bounds)
        let origin = WindowParking.restoredOrigin(
            of: window.frame, bounds: display.bounds, workArea: display.workArea, screens: screens)
        guard window.setOrigin(origin), let actual = window.element.origin else { return false }
        return !WindowParking.isHidden(CGRect(origin: actual, size: window.frame.size), on: screens)
    }
}

enum Windows {
    /// How many scans in a row each app left unanswered.
    private static var timeouts: [pid_t: Int] = [:]
    private static let timeoutLimit = 3

    /// False when the app has ignored several scans in a row. One late answer does not count.
    static func isResponding(_ pid: pid_t) -> Bool {
        timeouts[pid, default: 0] < timeoutLimit
    }

    /// Asks the app right now and waits up to `timeout` seconds for the answer.
    static func answers(_ pid: pid_t, within timeout: Float) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, timeout)
        let answered = application.read(kAXWindowsAttribute).result != .cannotComplete
        if answered { timeouts[pid] = nil }
        return answered
    }

    private struct OnscreenWindow {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
    }

    /// The window's frame when the window server shows it on screen right now, otherwise nil
    /// (closed, minimised, behind another tab, on another Space, app hidden).
    static func onscreenFrame(of id: CGWindowID) -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let entry = info.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }),
              (entry[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    /// The window's current frame from the window server, or nil when the window no longer exists.
    static func currentFrame(of id: CGWindowID) -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let entry = info.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }),
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    static func visible(on displays: [Display], recovering ids: Set<CGWindowID> = []) -> [ManagedWindow]? {
        let options: CGWindowListOption = ids.isEmpty ? [.optionOnScreenOnly, .excludeDesktopElements] : .excludeDesktopElements
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]
        else { return nil }

        let onscreen: [OnscreenWindow] = info.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let number = entry[kCGWindowNumber as String] as? NSNumber,
                  ids.isEmpty || ids.contains(number.uint32Value),
                  let owner = entry[kCGWindowOwnerPID as String] as? NSNumber,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return OnscreenWindow(id: number.uint32Value, pid: owner.int32Value, frame: frame)
        }

        let byPID = Dictionary(grouping: onscreen, by: \.pid)
        if ids.isEmpty { timeouts = timeouts.filter { byPID[$0.key] != nil } }
        var matched: [CGWindowID: ManagedWindow] = [:]
        for (pid, windows) in byPID {
            guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  !app.isHidden, pid != ProcessInfo.processInfo.processIdentifier else { continue }
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, 0.15)
            let answer = application.read(kAXWindowsAttribute)
            timeouts[pid] = answer.result == .cannotComplete ? timeouts[pid, default: 0] + 1 : nil
            guard let elements = answer.value as? [AXUIElement] else { continue }

            for element in elements {
                guard element.attribute(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                      element.attribute(kAXMinimizedAttribute) as? Bool != true,
                      element.attribute("AXFullScreen") as? Bool != true,
                      let frame = element.frame,
                      let window = windows.first(where: { matched[$0.id] == nil && $0.id == element.windowNumber })
                          // Without a number (or when it fails), the frame has to do.
                          ?? windows.first(where: { matched[$0.id] == nil && $0.frame.isClose(to: frame, tolerance: 2) }),
                      let display = displays.max(by: {
                          $0.bounds.intersectionArea(with: frame) < $1.bounds.intersectionArea(with: frame)
                      }), !ids.isEmpty || display.bounds.intersectionArea(with: frame) > 0,
                      element.isSettable(kAXPositionAttribute), element.isSettable(kAXSizeAttribute)
                else { continue }
                matched[window.id] = ManagedWindow(
                    id: window.id, app: app, element: element, displayID: display.id, frame: frame
                )
            }
        }

        return onscreen.compactMap { matched[$0.id] }
    }

    /// Ends the app at once. `forceTerminate()` is not enough: for Chrome and Brave, stuck so that
    /// they ignored Accessibility and Apple Events, it returned true and left them running.
    static func forceQuit(_ app: NSRunningApplication) {
        guard !app.isTerminated, app.processIdentifier > 0 else { return }
        kill(app.processIdentifier, SIGKILL)
    }

    /// Windows outside every screen that are not in `known`, for example because their app did not
    /// answer when TilingMac started. `window` is nil when the app does not answer now either.
    static func strays(
        on displays: [Display], known: Set<CGWindowID>
    ) -> [(id: CGWindowID, app: NSRunningApplication, window: ManagedWindow?)] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let screens = displays.map(\.bounds)
        let outside = info.compactMap { entry -> (id: CGWindowID, app: NSRunningApplication)? in
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value, !known.contains(id),
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  min(frame.width, frame.height) >= 100, WindowParking.isHidden(frame, on: screens),
                  let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular
            else { return nil }
            return (id, app)
        }
        guard !outside.isEmpty else { return [] }
        let managed = visible(on: displays, recovering: Set(outside.map(\.id))) ?? []
        return outside.compactMap { id, app in
            let window = managed.first { $0.id == id }
            // A window that an answering app does not list as a standard window is not ours to move.
            guard window != nil || !isResponding(app.processIdentifier) else { return nil }
            return (id, app, window)
        }
    }

    static func focused(in windows: [ManagedWindow]) -> ManagedWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let value = application.attribute(kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return windows.first { $0.app.processIdentifier == app.processIdentifier && CFEqual($0.element, value) }
    }
}

private extension AXUIElement {
    func read(_ name: String) -> (result: AXError, value: CFTypeRef?) {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return (result, result == .success ? value : nil)
    }

    func attribute(_ name: String) -> CFTypeRef? {
        read(name).value
    }

    func isSettable(_ name: String) -> Bool {
        var result = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &result) == .success && result.boolValue
    }

    var windowNumber: CGWindowID? {
        var number: CGWindowID = 0
        guard axWindowNumber(self, &number) == .success, number != 0 else { return nil }
        return number
    }

    var origin: CGPoint? {
        guard let position = attribute(kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin) else { return nil }
        return origin
    }

    var frame: CGRect? {
        guard let origin, let size = attribute(kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var dimensions = CGSize.zero
        guard AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: origin, size: dimensions)
    }
}

private extension CGRect {
    func isClose(to other: CGRect, tolerance: CGFloat) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    func intersectionArea(with other: CGRect) -> CGFloat {
        let overlap = intersection(other)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
}
