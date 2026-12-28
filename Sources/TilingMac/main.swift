import AppKit
import ApplicationServices
import OSLog
import TilingLayout
import UniformTypeIdentifiers

final class TilingApp: NSObject, NSApplicationDelegate {
    private struct DisplayState {
        var order: [CGWindowID] = []
        var layout = Layout()
        var workArea = CGRect.null
    }

    private struct Workspace {
        var displays: [CGDirectDisplayID: DisplayState] = [:]
        var parked: [ParkedWindow] = []
        var lastFocus: ManagedWindow?
    }

    private var displays: [Display] = []
    private var windows: [ManagedWindow] = []
    private var workspaces: [Int: Workspace] = [:]
    private var session = SavedSession.load()
    private var activeWorkspace = 1
    private var lastSavedSession: SavedSession?
    private var windowRecords: [String: (index: Int, window: ManagedWindow)] = [:]
    private var pendingMonitors: Set<Int> = []
    private var monitorAttempts: [Int: Int] = [:]
    private static let monitorAttemptLimit = 3
    private var scans = ScanHistory()
    /// Tabs that replaced another tab of the same window in the last scan (old window → new window).
    private var tabSuccessors: [CGWindowID: CGWindowID] = [:]
    /// When each window was last on screen, so a tab switch that spans two scans is still recognised.
    private var lastSeen: [String: TimeInterval] = [:]
    private static let tabSwitchWindow: TimeInterval = 2
    private var checkedForParkedWindows = false
    private var parkedRecoveryAttempts = 0
    private static let parkedRecoveryLimit = 5
    private var activeRestoreRetries = 0
    private var nextActiveRestore: TimeInterval = 0
    private var constrainedApps: [CGDirectDisplayID: Set<String>] = [:]
    private var states: [CGDirectDisplayID: DisplayState] {
        get { workspaces[activeWorkspace]?.displays ?? [:] }
        set { workspaces[activeWorkspace, default: Workspace()].displays = newValue }
    }
    private var focusAfterSwitch = false
    private var changingWorkspace = false
    private var activatedApp: NSRunningApplication?
    private var returningWindows: [ManagedWindow] = []
    private var finishReturningBy: TimeInterval = 0
    private var timer: Timer?
    private var shortcuts: GlobalShortcuts?
    /// Windows missing from the scan that keep their place for now, and since when each is missing.
    private var heldMissing: [CGWindowID: ManagedWindow] = [:]
    private var missingSince: [CGWindowID: TimeInterval] = [:]
    private static let missingGrace: TimeInterval = 3
    /// Where windows that dropped out of the order were, so they get their place back when they return
    /// (after the screen saver or a locked screen, for example), whatever the saved session says.
    private var departed: [CGWindowID: (displayID: CGDirectDisplayID, workspace: Int, rank: Int)] = [:]
    /// The screen is locked or the screen saver is running: the window list is useless meanwhile.
    private var screenAway = false
    /// Commands that arrived while windows were settling; they run in order once a scan succeeds.
    private var deferredCommands: [(command: Command, displayID: CGDirectDisplayID?, deadline: TimeInterval)] = []
    private var deferredRetryScheduled = false
    private static let deferredCommandLimit: TimeInterval = 1.5
    private var workspaceItem: NSStatusItem?
    private struct WorkspaceIndicator: Equatable {
        let number: Int
        let active: Bool
        let occupied: Bool
    }

    private var indicators: [WorkspaceIndicator] = []
    private let workspaceFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
    private let workspaceSpacing = "  "
    private let menu = NSMenu()
    private let floatingAppsMenu = NSMenu()
    private let mirrorMenu = NSMenu()
    private let hiddenWindowsMenu = NSMenu()
    /// The app that was just restarted from the menu and whose window is still to be shown.
    private var reopened: (pid: pid_t, deadline: TimeInterval)?
    /// A window the menu offers to bring back. `workspace` is nil when no workspace knows it.
    private struct HiddenWindow {
        let app: NSRunningApplication
        let window: ManagedWindow?
        let workspace: Int?
    }
    private let gapMenu = NSMenu()
    private let mainRulesMenu = NSMenu()
    private static let mainRulesKey = "mainWindowRules"
    private var mainRules: [MainWindowRule] = {
        guard let data = UserDefaults.standard.data(forKey: mainRulesKey) else { return [] }
        return (try? JSONDecoder().decode([MainWindowRule].self, from: data)) ?? []
    }()
    private static let gapKey = "windowGap"
    private static let gapPresets: [CGFloat] = [0, 3, 7, 12, 16, 24]
    private var gap: CGFloat = {
        guard let stored = UserDefaults.standard.object(forKey: gapKey) as? Double else { return Layout.defaultGap }
        return min(Layout.gapRange.upperBound, max(Layout.gapRange.lowerBound, CGFloat(stored)))
    }()
    private static let floatingAppsKey = "floatingApps"
    private static let defaultFloatingApps = [
        "com.apple.systempreferences": tr("System Settings", "Systemeinstellungen"),
        "com.sonicwall.sonicwall-mobile-connect": "SonicWall Mobile Connect",
    ]
    private var floatingApps = UserDefaults.standard.dictionary(forKey: floatingAppsKey) as? [String: String]
        ?? defaultFloatingApps
    private var floatingAppsChanged = false
    private var workspaceMenuItems: [NSMenuItem] = []
    private let workspaceShortcutLabel = tr("⌥⌘1–0 Move · ⌘1–0 Switch", "⌥⌘1–0 Verschieben · ⌘1–0 Wechseln")
    private let workspaceHelp = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var layoutItems: [Shortcut: NSMenuItem] = [:]
    private let statusLine = NSMenuItem(title: tr("TilingMac is starting …", "TilingMac startet …"), action: nil, keyEquivalent: "")
    private let issueLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let retileItem = NSMenuItem(title: tr("Retile now", "Jetzt neu anordnen"), action: #selector(retileAll), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: tr("Pause tiling", "Tiling pausieren"), action: #selector(togglePause), keyEquivalent: "")
    private let accessItem = NSMenuItem(title: tr("Open Accessibility settings", "Freigabeeinstellungen öffnen"), action: #selector(openAccessSettings), keyEquivalent: "")
    private let logger = Logger(subsystem: "local.tilingmac.app", category: "Layout")
    private var paused = false
    private var settleUntil: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        if WorkspaceCommand.numbers.contains(session.activeWorkspace) {
            activeWorkspace = session.activeWorkspace
        }
        lastSavedSession = session
        configureMenu()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        requestAccess()
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        let parked = workspaces.values.flatMap(\.parked)
        for window in windows + parked.map(\.window) where window.exists {
            guard let index = windowRecords[window.instanceKey]?.index else { continue }
            session.windows[index].fingerprint = window.fingerprint() ?? session.windows[index].fingerprint
        }
        restoreAllParkedWindows(on: Display.connected())
    }

    /// Brings back the parked windows of every workspace. Windows that cannot be moved stay parked.
    @discardableResult
    private func restoreAllParkedWindows(on connected: [Display]) -> Int {
        var failed = 0
        for number in Array(workspaces.keys) {
            let remaining = (workspaces[number]?.parked ?? []).filter { entry in
                entry.window.exists && !restore(entry, on: connected)
            }
            failed += remaining.count
            workspaces[number]?.parked = remaining
        }
        saveSession()
        return failed
    }

    private func configureMenu() {
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        issueLine.isEnabled = false
        issueLine.isHidden = true
        menu.addItem(issueLine)
        menu.addItem(.separator())
        for entry in [accessItem, pauseItem, retileItem] {
            entry.target = self
            menu.addItem(entry)
        }
        let workspaceSubmenu = NSMenu()
        let workspaceEntry = NSMenuItem(title: tr("Switch workspace", "Arbeitsfläche wechseln"), action: nil, keyEquivalent: "")
        workspaceEntry.submenu = workspaceSubmenu
        for number in WorkspaceCommand.numbers {
            let entry = NSMenuItem(title: tr("Workspace \(number)", "Arbeitsfläche \(number)"), action: #selector(selectWorkspace), keyEquivalent: "")
            entry.target = self
            entry.tag = number
            workspaceSubmenu.addItem(entry)
            workspaceMenuItems.append(entry)
        }
        menu.addItem(workspaceEntry)
        let hiddenEntry = NSMenuItem(title: tr("Bring back a window", "Fenster zurückholen"), action: nil, keyEquivalent: "")
        hiddenWindowsMenu.autoenablesItems = false
        hiddenEntry.submenu = hiddenWindowsMenu
        menu.addItem(hiddenEntry)
        let floatingEntry = NSMenuItem(title: tr("Floating apps", "Schwebende Apps"), action: nil, keyEquivalent: "")
        floatingEntry.submenu = floatingAppsMenu
        rebuildFloatingAppsMenu()
        menu.addItem(floatingEntry)
        let mirrorEntry = NSMenuItem(title: tr("Mirror layout on monitor", "Layout auf Monitor spiegeln"), action: nil, keyEquivalent: "")
        mirrorMenu.autoenablesItems = false
        mirrorEntry.submenu = mirrorMenu
        menu.addItem(mirrorEntry)
        let mainRulesEntry = NSMenuItem(title: tr("Always as main window", "Immer als Hauptfenster"), action: nil, keyEquivalent: "")
        mainRulesEntry.submenu = mainRulesMenu
        rebuildMainRulesMenu()
        menu.addItem(mainRulesEntry)
        let gapEntry = NSMenuItem(title: tr("Window gap", "Fensterabstand"), action: nil, keyEquivalent: "")
        gapEntry.submenu = gapMenu
        rebuildGapMenu()
        menu.addItem(gapEntry)
        menu.addItem(.separator())

        workspaceHelp.title = workspaceShortcutLabel
        workspaceHelp.isEnabled = false
        menu.addItem(workspaceHelp)
        let help = NSMenuItem(title: tr("Shortcuts", "Tastenkürzel"), action: nil, keyEquivalent: "")
        help.isEnabled = false
        menu.addItem(help)
        for shortcut in Shortcut.allCases {
            let entry = NSMenuItem(title: shortcut.label, action: #selector(performMenuShortcut), keyEquivalent: shortcut.menuKey)
            entry.keyEquivalentModifierMask = shortcut.menuModifiers
            entry.target = self
            entry.tag = Int(shortcut.rawValue)
            menu.addItem(entry)
            layoutItems[shortcut] = entry
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: tr("Quit TilingMac", "TilingMac beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Workspaces"
        workspaceItem = item
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(workspaceClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        renderWorkspaces()
        let visibilityRestored = "didRestoreWorkspaceMenuBarVisibility"
        if !UserDefaults.standard.bool(forKey: visibilityRestored) {
            item.isVisible = true
            if item.isVisible { UserDefaults.standard.set(true, forKey: visibilityRestored) }
        }
        logger.notice("Menu bar item \(button.title, privacy: .public), visible: \(item.isVisible, privacy: .public)")
    }

    private func updateMirrorMenu() {
        let screens = Display.connected()
        let counts = Dictionary(grouping: screens, by: \.name)
        let enabled = AXIsProcessTrusted() && !paused
        mirrorMenu.removeAllItems()
        for (index, display) in screens.enumerated() {
            let name = (counts[display.name]?.count ?? 0) > 1 ? "\(display.name) (\(index + 1))" : display.name
            let item = NSMenuItem(title: name, action: #selector(mirrorOnMonitor), keyEquivalent: "")
            item.target = self
            item.tag = Int(display.id)
            item.isEnabled = enabled
            mirrorMenu.addItem(item)
        }
    }

    @objc private func mirrorOnMonitor(_ item: NSMenuItem) {
        run(.layout(.mirror), on: CGDirectDisplayID(item.tag))
    }

    @objc private func workspaceClicked(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .leftMouseUp,
           !event.modifierFlags.contains(.control), AXIsProcessTrusted(), !paused,
           let window = button.window {
            let point = button.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            let textWidth = button.attributedTitle.size().width
            let gap = (workspaceSpacing as NSString).size(withAttributes: [.font: workspaceFont]).width
            let step = ("1" as NSString).size(withAttributes: [.font: workspaceFont]).width + gap
            let left = button.bounds.midX - textWidth / 2
            let index = Int(floor((point.x - left + gap / 2) / step))
            if indicators.indices.contains(index) {
                run(.workspace(.activate(indicators[index].number)))
                return
            }
        }
        updateMirrorMenu()
        updateHiddenWindowsMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY), in: button)
    }

    /// Lists the windows of the other workspaces and those that got stuck outside the screens.
    private func updateHiddenWindowsMenu() {
        hiddenWindowsMenu.removeAllItems()
        var entries: [HiddenWindow] = []
        if AXIsProcessTrusted() {
            for number in WorkspaceCommand.numbers {
                for entry in workspaces[number]?.parked ?? [] where entry.window.exists {
                    entries.append(HiddenWindow(app: entry.window.app, window: entry.window, workspace: number))
                }
            }
            let known = Set(workspaces.values.flatMap(\.parked).map(\.window.id))
            entries += Windows.strays(on: Display.connected(), known: known).map {
                HiddenWindow(app: $0.app, window: $0.window, workspace: nil)
            }
        }
        for entry in entries {
            let item = NSMenuItem(title: label(of: entry), action: #selector(bringBackWindow), keyEquivalent: "")
            item.target = self
            item.representedObject = entry
            hiddenWindowsMenu.addItem(item)
        }
        if entries.isEmpty {
            let title = AXIsProcessTrusted() ? tr("No hidden windows", "Keine ausgeblendeten Fenster")
                : tr("Accessibility access is missing", "Freigabe für Bedienungshilfen fehlt")
            let none = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            none.isEnabled = false
            hiddenWindowsMenu.addItem(none)
        }
    }

    private func label(of entry: HiddenWindow) -> String {
        var label = entry.app.localizedName ?? tr("Unknown app", "Unbekannte App")
        let responding = Windows.isResponding(entry.app.processIdentifier)
        if responding, let title = entry.window?.title, !title.isEmpty, title != label {
            label += " – " + (title.count > 50 ? title.prefix(50) + "…" : title)
        }
        if let number = entry.workspace { label += tr(" (workspace \(number))", " (Arbeitsfläche \(number))") }
        if !responding { label += tr(" · not responding", " · reagiert nicht") }
        return label
    }

    @objc private func bringBackWindow(_ item: NSMenuItem) {
        guard let entry = item.representedObject as? HiddenWindow else { return }
        guard Windows.answers(entry.app.processIdentifier, within: 1) else {
            offerRelaunch(of: entry.app)
            return
        }
        // The app may have started to answer only now.
        guard let window = entry.window ?? Windows.strays(on: Display.connected(), known: [])
            .first(where: { $0.app.processIdentifier == entry.app.processIdentifier })?.window else {
            reportIssue(tr("The window is no longer there.", "Das Fenster ist nicht mehr da."))
            return
        }
        bringBack(window, from: entry.workspace)
    }

    /// Shows a hidden window on the active workspace, which it belongs to from then on.
    private func bringBack(_ window: ManagedWindow, from number: Int?) {
        let connected = Display.connected()
        let parked = number.flatMap { workspaces[$0]?.parked.first { $0.window.matches(window) } }
        guard restore(parked ?? ParkedWindow(window: window, hiddenFrame: window.frame), on: connected) else {
            reportIssue(tr("The window could not be moved.", "Das Fenster ließ sich nicht verschieben."))
            return
        }
        if let number { workspaces[number]?.parked.removeAll { $0.window.matches(window) } }
        guard !paused else {
            // It returns to its own workspace when tiling resumes.
            saveSession()
            window.focus()
            return
        }
        if let number, number != activeWorkspace {
            for display in Array((workspaces[number]?.displays ?? [:]).keys) {
                workspaces[number]?.displays[display]?.order.removeAll { $0 == window.id }
            }
            if workspaces[number]?.lastFocus?.matches(window) == true { workspaces[number]?.lastFocus = nil }
        }
        let display = connected.first { $0.id == window.displayID } ?? connected.first
        if let app = window.appKey, let display {
            // Assign it before the next scan, which would otherwise hide it again.
            let index = windowRecords[window.instanceKey]?.index ?? bind(window, app: app, on: display)
            if session.windows[index].placement.workspace != activeWorkspace {
                session.windows[index].placement.workspace = activeWorkspace
                session.windows[index].placement.order = Int.max
            }
        }
        workspaces[activeWorkspace, default: Workspace()].lastFocus = window
        returningWindows.append(window)
        saveSession()
        reportIssue(nil)
        focusAfterSwitch = true
        let now = ProcessInfo.processInfo.systemUptime
        finishReturningBy = now + 0.35
        settleUntil = now + 0.06
        scheduleWorkspaceRefresh()
    }

    /// An app that ignores macOS cannot be moved by anyone. Restarting it is the only way out.
    private func offerRelaunch(of app: NSRunningApplication) {
        guard let url = app.bundleURL else { return }
        let name = app.localizedName ?? url.deletingPathExtension().lastPathComponent
        let alert = NSAlert()
        alert.messageText = tr("\(name) is not responding", "\(name) reagiert nicht")
        alert.informativeText = tr(
            "TilingMac cannot move its window until the app is restarted. If it does not quit by itself, it is forced to. Unsaved changes in \(name) can be lost.",
            "TilingMac kann das Fenster erst nach einem Neustart der App verschieben. Beendet sie sich nicht selbst, wird sie dazu gezwungen. Nicht gesicherte Änderungen in \(name) können verloren gehen.")
        alert.addButton(withTitle: tr("Cancel", "Abbrechen"))
        alert.addButton(withTitle: tr("Quit and reopen", "Beenden und neu öffnen"))
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        app.terminate()
        relaunch(app, name: name, at: url, forceAfter: 3, giveUpAfter: 10)
    }

    private func relaunch(
        _ app: NSRunningApplication, name: String, at url: URL, forceAfter: TimeInterval?, giveUpAfter: TimeInterval
    ) {
        if app.isTerminated {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] app, error in
                DispatchQueue.main.async {
                    if let app {
                        self?.reopened = (app.processIdentifier, ProcessInfo.processInfo.systemUptime + 20)
                    }
                    guard let error else { return }
                    self?.reportIssue(tr("\(name) could not be reopened: ", "\(name) ließ sich nicht wieder öffnen: ") + error.localizedDescription)
                }
            }
            return
        }
        var force = forceAfter
        if let remaining = forceAfter, remaining <= 0 {
            // An app that answers again may be asking whether to save, so it is left alone.
            guard !Windows.answers(app.processIdentifier, within: 0.5) else {
                reportIssue(tr("\(name) is responding again and was not forced to quit.",
                               "\(name) reagiert wieder und wurde nicht zwangsweise beendet."))
                return
            }
            Windows.forceQuit(app)
            force = nil
        }
        guard giveUpAfter > 0 else {
            reportIssue(tr("\(name) could not be quit.", "\(name) ließ sich nicht beenden."))
            return
        }
        let step: TimeInterval = 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + step) { [weak self] in
            self?.relaunch(app, name: name, at: url, forceAfter: force.map { $0 - step }, giveUpAfter: giveUpAfter - step)
        }
    }

    /// The window of a reopened app goes back to its old workspace as soon as it appears. The user asked
    /// for it, so it is shown on the active workspace instead.
    private func showReopenedApp() {
        guard let app = reopened else { return }
        guard ProcessInfo.processInfo.systemUptime < app.deadline else {
            reopened = nil
            return
        }
        if windows.contains(where: { $0.app.processIdentifier == app.pid }) {
            reopened = nil
            return
        }
        for number in WorkspaceCommand.numbers where number != activeWorkspace {
            guard let entry = workspaces[number]?.parked.first(where: { $0.window.app.processIdentifier == app.pid })
            else { continue }
            reopened = nil
            bringBack(entry.window, from: number)
            return
        }
    }

    /// Names the apps among `entries` that do not respond, nil when all of them do.
    private func notResponding(_ entries: [ParkedWindow]) -> String? {
        let names = Set(entries.filter { !$0.window.isResponding }.map { $0.window.app.localizedName ?? "?" })
        guard !names.isEmpty else { return nil }
        return tr("Not responding, windows stay hidden: ", "Reagiert nicht, Fenster bleiben ausgeblendet: ")
            + names.sorted().joined(separator: ", ")
    }

    @objc private func selectWorkspace(_ item: NSMenuItem) {
        run(.workspace(.activate(item.tag)))
    }

    private func rebuildFloatingAppsMenu() {
        floatingAppsMenu.removeAllItems()
        floatingAppsMenu.autoenablesItems = false
        let apps = floatingApps.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
        for (bundleID, name) in apps {
            let entry = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            let actions = NSMenu()
            let remove = NSMenuItem(title: tr("Tile again", "Wieder ins Tiling aufnehmen"), action: #selector(removeFloatingApp), keyEquivalent: "")
            remove.target = self
            remove.representedObject = bundleID
            actions.addItem(remove)
            entry.submenu = actions
            floatingAppsMenu.addItem(entry)
        }
        if !apps.isEmpty { floatingAppsMenu.addItem(.separator()) }

        let add = NSMenuItem(title: tr("Add app …", "App hinzufügen …"), action: #selector(addFloatingApp), keyEquivalent: "")
        add.target = self
        floatingAppsMenu.addItem(add)
        let reset = NSMenuItem(title: tr("Restore default list", "Standardliste wiederherstellen"), action: #selector(resetFloatingApps), keyEquivalent: "")
        reset.target = self
        reset.isEnabled = floatingApps != Self.defaultFloatingApps
        floatingAppsMenu.addItem(reset)
    }

    private func rebuildMainRulesMenu() {
        mainRulesMenu.removeAllItems()
        mainRulesMenu.autoenablesItems = false
        for (index, rule) in mainRules.enumerated() {
            let entry = NSMenuItem(title: summary(of: rule), action: nil, keyEquivalent: "")
            let actions = NSMenu()
            let remove = NSMenuItem(title: tr("Remove rule", "Regel entfernen"), action: #selector(removeMainRule), keyEquivalent: "")
            remove.target = self
            remove.tag = index
            actions.addItem(remove)
            entry.submenu = actions
            mainRulesMenu.addItem(entry)
        }
        if !mainRules.isEmpty { mainRulesMenu.addItem(.separator()) }
        let add = NSMenuItem(title: tr("Rule for the active window …", "Regel für das aktive Fenster …"), action: #selector(addMainRule), keyEquivalent: "")
        add.target = self
        mainRulesMenu.addItem(add)
    }

    /// Asks how windows like the focused one should be recognised and adds a rule for them.
    @objc private func addMainRule() {
        guard updateWindows() != nil, let window = Windows.focused(in: windows), let app = window.appKey else {
            reportIssue(tr("No window in front to create a rule for.", "Kein Fenster im Vordergrund, für das eine Regel angelegt werden kann."))
            return
        }
        let appName = window.app.localizedName ?? app
        let title = window.title ?? ""
        let alert = NSAlert()
        alert.messageText = tr("Always show \(appName) as main window", "\(appName) immer als Hauptfenster")
        alert.informativeText = tr("Matching windows take the main tile when they appear.", "Passende Fenster kommen beim Öffnen in die Hauptkachel.")
            + "\n\n" + tr("Title of the active window:", "Titel des aktiven Fensters:") + "\n"
            + (title.isEmpty ? tr("(untitled)", "(ohne Titel)") : title)
        let choice = NSPopUpButton(frame: NSRect(x: 0, y: 30, width: 300, height: 26), pullsDown: false)
        choice.addItems(withTitles: [
            tr("Title contains", "Titel enthält"), tr("Title does not contain", "Titel enthält nicht"),
            tr("All windows of the app", "Alle Fenster der App"),
        ])
        let field = NSTextField(string: title)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        field.placeholderString = tr("Text in the window title", "Text im Fenstertitel")
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 56))
        accessory.addSubview(choice)
        accessory.addSubview(field)
        alert.accessoryView = accessory
        alert.addButton(withTitle: tr("Add rule", "Regel anlegen"))
        alert.addButton(withTitle: tr("Cancel", "Abbrechen"))
        alert.window.initialFirstResponder = field
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let match: MainWindowRule.Match = [.contains, .excludes, .any][choice.indexOfSelectedItem]
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let rule = MainWindowRule(app: app, appName: appName, match: match, text: text)
        if !mainRules.contains(rule) { mainRules.append(rule) }
        saveMainRules()
        window.focus()
        if rule.matches(app: app, title: window.title) { promoteToMain(window.id) }
    }

    @objc private func removeMainRule(_ item: NSMenuItem) {
        guard mainRules.indices.contains(item.tag) else { return }
        mainRules.remove(at: item.tag)
        saveMainRules()
    }

    private func summary(of rule: MainWindowRule) -> String {
        switch rule.match {
        case .any: return tr("\(rule.appName): all windows", "\(rule.appName): alle Fenster")
        case .contains: return tr("\(rule.appName): title contains “\(rule.text)”", "\(rule.appName): Titel enthält „\(rule.text)“")
        case .excludes:
            return tr("\(rule.appName): title does not contain “\(rule.text)”", "\(rule.appName): Titel enthält nicht „\(rule.text)“")
        }
    }

    private func saveMainRules() {
        if let data = try? JSONEncoder().encode(mainRules) {
            UserDefaults.standard.set(data, forKey: Self.mainRulesKey)
        }
        rebuildMainRulesMenu()
    }

    private func isMainByRule(_ window: ManagedWindow) -> Bool {
        let rules = mainRules.filter { $0.app == window.appKey }
        guard !rules.isEmpty, !isFloating(window) else { return false }
        let title = window.title
        return rules.contains { $0.matches(app: window.appKey, title: title) }
    }

    private func promoteToMain(_ id: CGWindowID) {
        guard let display = states.first(where: { $0.value.order.contains(id) })?.key,
              var state = states[display], state.order.first != id else { return }
        state.order.removeAll { $0 == id }
        state.order.insert(id, at: 0)
        states[display] = state
        apply([display])
    }

    private func rebuildGapMenu() {
        gapMenu.removeAllItems()
        for value in Self.gapPresets {
            let entry = NSMenuItem(title: "\(Int(value)) pt", action: #selector(selectGap), keyEquivalent: "")
            entry.target = self
            entry.representedObject = Double(value)
            entry.state = value == gap ? .on : .off
            gapMenu.addItem(entry)
        }
        gapMenu.addItem(.separator())
        let custom = Self.gapPresets.contains(gap)
            ? tr("Custom …", "Eigener Wert …")
            : tr("Custom (\(Int(gap)) pt) …", "Eigener Wert (\(Int(gap)) pt) …")
        let entry = NSMenuItem(title: custom, action: #selector(enterGap), keyEquivalent: "")
        entry.target = self
        entry.state = Self.gapPresets.contains(gap) ? .off : .on
        gapMenu.addItem(entry)
    }

    @objc private func selectGap(_ item: NSMenuItem) {
        guard let value = item.representedObject as? Double else { return }
        setGap(CGFloat(value))
    }

    @objc private func enterGap() {
        let alert = NSAlert()
        alert.messageText = tr("Window gap", "Fensterabstand")
        alert.informativeText = tr("Space between windows and to the screen edge in points ",
                                   "Abstand zwischen den Fenstern und zum Bildschirmrand in Punkten ")
            + "(\(Int(Layout.gapRange.lowerBound))–\(Int(Layout.gapRange.upperBound)))."
        let field = NSTextField(string: "\(Int(gap))")
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: Double(Layout.gapRange.lowerBound))
        formatter.maximum = NSNumber(value: Double(Layout.gapRange.upperBound))
        field.formatter = formatter
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Apply", "Übernehmen"))
        alert.addButton(withTitle: tr("Cancel", "Abbrechen"))
        alert.window.initialFirstResponder = field
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        setGap(CGFloat(field.integerValue))
    }

    private func setGap(_ value: CGFloat) {
        gap = min(Layout.gapRange.upperBound, max(Layout.gapRange.lowerBound, value.rounded()))
        UserDefaults.standard.set(Double(gap), forKey: Self.gapKey)
        rebuildGapMenu()
        refresh(force: true)
    }

    @objc private func addFloatingApp() {
        let panel = NSOpenPanel()
        panel.title = tr("Choose a floating app", "Schwebende App auswählen")
        panel.prompt = tr("Add", "Hinzufügen")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        panel.begin { [weak self] response in
            guard let self, response == .OK, let url = panel.url,
                  let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            let name = FileManager.default.displayName(atPath: url.path)
            self.floatingApps[bundleID.lowercased()] = name
            self.saveFloatingApps()
        }
    }

    @objc private func removeFloatingApp(_ item: NSMenuItem) {
        guard let bundleID = item.representedObject as? String else { return }
        floatingApps.removeValue(forKey: bundleID)
        saveFloatingApps()
    }

    @objc private func resetFloatingApps() {
        floatingApps = Self.defaultFloatingApps
        saveFloatingApps()
    }

    private func saveFloatingApps() {
        UserDefaults.standard.set(floatingApps, forKey: Self.floatingAppsKey)
        rebuildFloatingAppsMenu()
        floatingAppsChanged = true
        refresh()
    }

    private func isFloating(_ window: ManagedWindow) -> Bool {
        guard let bundleID = window.app.bundleIdentifier else { return false }
        return floatingApps[bundleID.lowercased()] != nil
    }

    private func renderWorkspaces() {
        guard let button = workspaceItem?.button else { return }
        let visible = WorkspaceCommand.numbers.compactMap { number -> WorkspaceIndicator? in
            let active = number == activeWorkspace
            let occupied = active ? !windows.isEmpty : !(workspaces[number]?.parked.isEmpty ?? true)
            guard (1...3).contains(number) || active || occupied else { return nil }
            return WorkspaceIndicator(number: number, active: active, occupied: occupied)
        }
        if indicators != visible {
            indicators = visible
            let numbers = visible.map { String($0.number) }.joined(separator: workspaceSpacing)
            let title = NSMutableAttributedString(string: numbers, attributes: [.font: workspaceFont])
            for (index, item) in visible.enumerated() {
                let range = NSRange(location: index * (1 + workspaceSpacing.utf16.count), length: 1)
                if item.active {
                    title.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                } else if !item.occupied {
                    title.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
                }
            }
            button.title = numbers
            button.attributedTitle = title
        }
        let label = tr("Workspace \(activeWorkspace) active", "Arbeitsfläche \(activeWorkspace) aktiv") + " · \(statusLine.title)"
        button.setAccessibilityLabel(label)
        button.toolTip = label
        for item in workspaceMenuItems { item.state = item.tag == activeWorkspace ? .on : .off }
    }

    private func requestAccess() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(prompt)
    }

    @objc private func openAccessSettings() {
        requestAccess()
        if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(settings)
        }
    }

    @objc private func togglePause() {
        paused.toggle()
        if paused {
            scans.pause()
            // Workspaces cannot be switched while paused, so every window has to be reachable.
            // On resume, windows that belong to another workspace are parked again.
            let failed = restoreAllParkedWindows(on: Display.connected())
            reportIssue(notResponding(workspaces.values.flatMap(\.parked))
                ?? (failed > 0 ? tr("\(failed) windows could not be shown.", "\(failed) Fenster ließen sich nicht einblenden.") : nil))
        }
        refresh(force: !paused)
    }

    @objc private func retileAll() {
        refresh(force: true)
    }

    @objc private func performMenuShortcut(_ item: NSMenuItem) {
        guard let shortcut = Shortcut(rawValue: UInt32(item.tag)) else { return }
        run(.layout(shortcut))
    }

    @objc private func spaceChanged(_ notification: Notification) {
        settleUntil = ProcessInfo.processInfo.systemUptime + 0.45
    }

    @objc private func applicationActivated(_ notification: Notification) {
        guard !changingWorkspace, !focusAfterSwitch, ProcessInfo.processInfo.systemUptime >= settleUntil else { return }
        activatedApp = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }

    private func updateWindows(followActivation: Bool = false) -> Set<CGDirectDisplayID>? {
        let trusted = AXIsProcessTrusted()
        accessItem.isHidden = trusted
        pauseItem.title = paused ? tr("Resume tiling", "Tiling fortsetzen") : tr("Pause tiling", "Tiling pausieren")
        pauseItem.isEnabled = trusted
        retileItem.isEnabled = trusted && !paused
        updateShortcuts(enabled: trusted && !paused)

        guard trusted else {
            report(tr("Accessibility access is missing", "Freigabe für Bedienungshilfen fehlt"))
            return nil
        }
        guard !paused else {
            report(tr("Tiling is paused", "Automatische Anordnung pausiert"))
            return nil
        }

        if Self.isScreenAway() {
            screenAway = true
            return nil
        }
        if screenAway {
            // Windows come back in stages after unlocking; start the grace period afresh.
            screenAway = false
            missingSince = [:]
            settleUntil = ProcessInfo.processInfo.systemUptime + 0.5
            return nil
        }
        guard ProcessInfo.processInfo.systemUptime >= settleUntil else { return nil }
        let connected = Display.connected()
        guard !connected.isEmpty else { return nil }
        if recoverParkedWindows(on: connected) {
            settleUntil = ProcessInfo.processInfo.systemUptime + 0.2
            return nil
        }
        guard let scanned = Windows.visible(on: connected) else {
            report(tr("Displays or window list not available right now", "Bildschirme oder Fensterliste gerade nicht verfügbar"))
            return nil
        }
        for number in Array(workspaces.keys) {
            workspaces[number]?.parked.removeAll { $0.window.app.isTerminated }
        }
        let onscreen = restorePlacements(for: scanned, on: connected)
        let activeParked = workspaces[activeWorkspace]?.parked ?? []
        let manuallyRestored = activeParked.filter { entry in onscreen.contains { $0.matches(entry.window) } }
        for entry in manuallyRestored { clearParking(for: entry.window) }
        workspaces[activeWorkspace]?.parked = activeParked.filter { entry in
            !manuallyRestored.contains { $0.window.matches(entry.window) }
        }
        let revealed = onscreen.compactMap { window -> (window: ManagedWindow, workspace: Int)? in
            guard let owner = WorkspaceCommand.numbers.first(where: { number in
                number != activeWorkspace && workspaces[number]?.parked.contains { $0.window.matches(window) } == true
            }) else { return nil }
            return (window, owner)
        }
        let revealedIDs = Set(revealed.map { $0.window.id })
        let visible = onscreen.filter { !revealedIDs.contains($0.id) }
        let count = visible.count
        let label = count > 0
            ? tr("\(count) \(count == 1 ? "window" : "windows") found", "\(count) Fenster erkannt")
            : tr("No suitable windows found", "Keine geeigneten Fenster erkannt")
        displays = connected
        windows = visible
        for window in returningWindows {
            guard let current = visible.first(where: { $0.matches(window) }), window.id != current.id else { continue }
            for display in Array(states.keys) {
                guard let index = states[display]?.order.firstIndex(of: window.id) else { continue }
                states[display]?.order[index] = current.id
            }
        }
        for (old, new) in tabSuccessors {
            for display in Array(states.keys) {
                guard let index = states[display]?.order.firstIndex(of: old) else { continue }
                states[display]?.order[index] = new
            }
        }
        let expired = ProcessInfo.processInfo.systemUptime >= finishReturningBy
        returningWindows.removeAll { entry in expired || visible.contains { $0.matches(entry) } }
        let pendingReturnIDs = Set(returningWindows.map(\.id))
        if !returningWindows.isEmpty { scheduleWorkspaceRefresh() }
        report(label)
        renderWorkspaces()
        states = states.filter { id, _ in connected.contains { $0.id == id } }
        let groups = Dictionary(grouping: visible, by: \.displayID)
        let held = heldWindows(visible: visible, on: connected)
        heldMissing = held
        var changed: Set<CGDirectDisplayID> = []

        for display in connected {
            var state = states[display.id] ?? DisplayState(layout: session.layouts[activeWorkspace]?[display.persistentID] ?? Layout())
            let ids = (groups[display.id] ?? []).map(\.id)
            let visibleIDs = Set(ids)
            let priorOrder = Set(state.order)
            let additions = (groups[display.id] ?? []).filter { !priorOrder.contains($0.id) }
            let merged = StackOrder.merged(
                previous: state.order,
                present: { visibleIDs.contains($0) || pendingReturnIDs.contains($0) },
                held: { held[$0]?.displayID == display.id },
                arrivals: additions.map { .init(id: $0.id, rank: departedRank(of: $0.id, on: display) ?? savedOrder(of: $0, on: display)) }
            )
            // A rule wins over the saved rank, also when TilingMac restarts.
            let mainArrivals = Set(additions.filter(isMainByRule).map(\.id))
            let order = MainWindowRule.promoted(merged, arrivals: additions.map(\.id), isMain: mainArrivals.contains)
            if order != state.order || display.workArea != state.workArea {
                changed.insert(display.id)
            }
            for (rank, id) in state.order.enumerated() where !order.contains(id) {
                departed[id] = (display.id, activeWorkspace, rank)
            }
            state.order = order
            state.workArea = display.workArea
            states[display.id] = state
        }
        let ordered = Set(states.values.flatMap(\.order))
        let open = Set(windowRecords.values.map(\.window.id))
        departed = departed.filter { id, _ in !ordered.contains(id) && open.contains(id) }
        recordCurrentPlacements()
        if followActivation && followApplicationActivation(onscreen: onscreen, revealed: revealed) {
            return nil
        }
        return changed
    }

    private func restorePlacements(for scanned: [ManagedWindow], on connected: [Display]) -> [ManagedWindow] {
        windowRecords = windowRecords.filter { !$0.value.window.app.isTerminated }
        pruneSession(scanned: scanned)
        let parked = workspaces.flatMap { number, workspace in workspace.parked.map { (number, $0) } }
        let previouslySeen = Set(session.windows.map(\.instance))
        let known = scanned.filter { previouslySeen.contains($0.instanceKey) }
        let new = scanned.filter { !previouslySeen.contains($0.instanceKey) }
        let lastScan = Set(scanned.map(\.instanceKey))
        let previousScan = scans.record(lastScan)
        var visible: [CGWindowID: ManagedWindow] = [:]
        let parkedKeys = Set(parked.map(\.1.window.instanceKey))
        let returningKeys = Set(returningWindows.map(\.instanceKey))
        let now = ProcessInfo.processInfo.systemUptime
        for key in lastScan { lastSeen[key] = now }
        lastSeen = lastSeen.filter { key, _ in windowRecords[key] != nil || lastScan.contains(key) }
        var vanishedTabs = windowRecords.filter { key, _ in
            !lastScan.contains(key) && now - (lastSeen[key] ?? -.infinity) <= Self.tabSwitchWindow
                && !parkedKeys.contains(key) && !returningKeys.contains(key)
        }.map { key, record in
            (key: key, candidate: TabSuccession.Candidate(
                id: record.window.id, pid: record.window.app.processIdentifier,
                lastFrame: record.window.frame, currentFrame: Windows.currentFrame(of: record.window.id),
                minimized: record.window.isMinimized
            ))
        }
        tabSuccessors = [:]

        for original in known + new {
            let key = original.instanceKey
            if let previous = returningWindows.first(where: { $0.matches(original) }),
               previous.instanceKey != key,
               let binding = windowRecords.removeValue(forKey: previous.instanceKey) {
                windowRecords[key] = (binding.index, original)
                session.windows[binding.index].instance = key
            }
            if let (number, entry) = parked.first(where: { $0.1.window.matches(original) }) {
                if entry.isStillHidden(original, on: connected) { continue }
                if original.frame.origin == entry.hiddenFrame.origin,
                   parkAgain(original, in: number, on: connected) { continue }
                visible[original.id] = original
                continue
            }
            guard let actual = connected.first(where: { $0.id == original.displayID }),
                  let app = original.appKey else {
                visible[original.id] = original
                continue
            }

            var window = original
            let prior = windowRecords[key]
            let index = prior?.index ?? bind(window, app: app, on: actual)
            // A newly selected tab takes over the place of the tab it replaces.
            var isTabSwitch = false
            let pid = original.app.processIdentifier
            if !previousScan.contains(key), !returningKeys.contains(key),
               vanishedTabs.contains(where: { $0.candidate.pid == pid }),
               let predecessor = TabSuccession.predecessor(
                   pid: pid, frame: original.frame, tabbed: original.isTabbed, among: vanishedTabs.map(\.candidate)),
               let position = vanishedTabs.firstIndex(where: { $0.candidate.id == predecessor }),
               let predecessorIndex = windowRecords[vanishedTabs[position].key]?.index {
                session.windows[index].placement = session.windows[predecessorIndex].placement
                tabSuccessors[predecessor] = original.id
                logger.notice("Tab switch: #\(predecessor) → #\(original.id) takes its place")
                vanishedTabs.remove(at: position)
                isTabSwitch = true
            }
            let destination = session.windows[index].placement
            // Windows of hidden apps and minimized windows miss workspace switches.
            // When they show up again, they go back to their own workspace.
            let reappeared = prior != nil && !previousScan.contains(key)
            if !isTabSwitch, prior == nil || reappeared, destination.workspace != activeWorkspace,
               WorkspaceCommand.numbers.contains(destination.workspace), let entry = window.park(on: connected) {
                recordParking(entry)
                workspaces[destination.workspace, default: Workspace()].parked.append(entry)
                continue
            }
            if !connected.contains(where: { $0.persistentID == destination.monitor }) {
                pendingMonitors.insert(index)
            } else if pendingMonitors.contains(index) {
                if actual.persistentID == destination.monitor {
                    pendingMonitors.remove(index)
                    monitorAttempts[index] = nil
                } else if let display = connected.first(where: { $0.persistentID == destination.monitor }) {
                    if let restored = window.relocated(to: display) {
                        window = restored
                        pendingMonitors.remove(index)
                        monitorAttempts[index] = nil
                    } else {
                        monitorAttempts[index, default: 0] += 1
                        if monitorAttempts[index, default: 0] >= Self.monitorAttemptLimit {
                            // Give up so the window stays where the app allows it and can be dragged away.
                            pendingMonitors.remove(index)
                            monitorAttempts[index] = nil
                            logger.notice("Window could not be moved to its saved monitor")
                        }
                    }
                }
            }
            windowRecords[key] = (index, window)
            visible[window.id] = window
        }
        return scanned.compactMap { visible[$0.id] }
    }

    private func bind(_ window: ManagedWindow, app: String, on display: Display) -> Int {
        let instance = window.instanceKey
        let fingerprint = window.fingerprint()
        let claimed = Set(windowRecords.values.map(\.index))
        let index = session.index(ofApp: app, instance: instance, fingerprint: fingerprint, excluding: claimed)
            ?? session.windows.count
        if index == session.windows.count {
            let hasLiveWindow = windowRecords.values.contains { $0.window.appKey == app }
            let placement = (!hasLiveWindow ? session.apps[app] : nil)
                ?? SavedSession.Placement(workspace: activeWorkspace, monitor: display.persistentID, order: Int.max)
            session.windows.append(.init(app: app, instance: instance, fingerprint: fingerprint, placement: placement))
        } else {
            session.windows[index].instance = instance
            session.windows[index].fingerprint = fingerprint ?? session.windows[index].fingerprint
            session.windows[index].hidden = nil
        }
        windowRecords[instance] = (index, window)
        pendingMonitors.insert(index)
        return index
    }

    /// Forgets windows that were closed and caps the entries kept for windows that are not open.
    private func pruneSession(scanned: [ManagedWindow]) {
        let seen = Set(scanned.map(\.instanceKey))
        let parked = Set(workspaces.values.flatMap(\.parked).map(\.window.instanceKey))
        let returning = Set(returningWindows.map(\.instanceKey))
        var closed: Set<Int> = []
        for (key, record) in windowRecords
        where !seen.contains(key) && !parked.contains(key) && !returning.contains(key) && !record.window.exists {
            windowRecords.removeValue(forKey: key)
            closed.insert(record.index)
        }
        let live = Set(windowRecords.values.map(\.index))
            .union(session.windows.indices.filter { seen.contains(session.windows[$0].instance) })
        guard let mapping = session.prune(closed: closed, live: live) else { return }
        windowRecords = windowRecords.compactMapValues { record in mapping[record.index].map { ($0, record.window) } }
        pendingMonitors = Set(pendingMonitors.compactMap { mapping[$0] })
        monitorAttempts = Dictionary(uniqueKeysWithValues: monitorAttempts.compactMap { index, count in
            mapping[index].map { ($0, count) }
        })
    }

    /// The place of a window that dropped out of this monitor's order earlier in this run.
    private func departedRank(of id: CGWindowID, on display: Display) -> Int? {
        guard let entry = departed[id], entry.displayID == display.id, entry.workspace == activeWorkspace else { return nil }
        return entry.rank
    }

    /// The screen is locked or the screen saver covers it.
    private static func isScreenAway() -> Bool {
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any],
           (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue == true {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
    }

    /// The window's last place on this monitor and workspace, nil when it has none.
    private func savedOrder(of window: ManagedWindow, on display: Display) -> Int? {
        guard let index = windowRecords[window.instanceKey]?.index else { return nil }
        let placement = session.windows[index].placement
        guard placement.workspace == activeWorkspace, placement.monitor == display.persistentID,
              placement.order != Int.max else { return nil }
        return placement.order
    }

    /// Windows of the order that this scan missed although they are still open and on screen,
    /// for example because their app answered too late. They keep their place for a short while.
    private func heldWindows(visible: [ManagedWindow], on connected: [Display]) -> [CGWindowID: ManagedWindow] {
        let now = ProcessInfo.processInfo.systemUptime
        let visibleIDs = Set(visible.map(\.id))
        let parkedIDs = Set(workspaces.values.flatMap(\.parked).map(\.window.id))
        let records = Dictionary(windowRecords.values.map { ($0.window.id, $0.window) }, uniquingKeysWith: { first, _ in first })
        var held: [CGWindowID: ManagedWindow] = [:]
        var since: [CGWindowID: TimeInterval] = [:]
        for (displayID, state) in states {
            for id in state.order where !visibleIDs.contains(id) && !parkedIDs.contains(id) {
                guard let window = records[id], !window.app.isTerminated, !window.app.isHidden else { continue }
                let start = missingSince[id] ?? now
                guard now - start <= Self.missingGrace,
                      let frame = Windows.onscreenFrame(of: id),
                      let display = connected.first(where: { $0.id == displayID }),
                      display.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
                held[id] = ManagedWindow(id: id, app: window.app, element: window.element, displayID: displayID, frame: frame)
                since[id] = start
            }
        }
        missingSince = since
        if !held.isEmpty {
            logger.debug("Holding the place of \(held.count, privacy: .public) briefly missing windows")
        }
        return held
    }

    private func recordCurrentPlacements() {
        let byID = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        for display in displays {
            guard let state = states[display.id] else { continue }
            for (order, id) in state.order.enumerated() {
                guard let window = byID[id], let index = windowRecords[window.instanceKey]?.index else { continue }
                let monitor = pendingMonitors.contains(index) ? session.windows[index].placement.monitor : display.persistentID
                let rank = pendingMonitors.contains(index) ? session.windows[index].placement.order : order
                session.windows[index].placement = .init(workspace: activeWorkspace, monitor: monitor, order: rank)
            }
        }
        var recorded: Set<String> = []
        for window in windows {
            guard let app = window.appKey, let index = windowRecords[window.instanceKey]?.index,
                  recorded.insert(app).inserted else { continue }
            session.apps[app] = session.windows[index].placement
        }
        saveSession()
    }

    private func saveSession() {
        session.activeWorkspace = activeWorkspace
        guard session != lastSavedSession else { return }
        do {
            try session.save()
            lastSavedSession = session
        } catch {
            logger.error("Workspaces could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func recordParking(_ entry: ParkedWindow) {
        guard let index = windowRecords[entry.window.instanceKey]?.index else { return }
        session.windows[index].hidden = .init(original: entry.window.frame, parked: entry.hiddenFrame)
    }

    private func clearParking(for window: ManagedWindow) {
        guard let index = windowRecords[window.instanceKey]?.index else { return }
        session.windows[index].hidden = nil
    }

    private func restore(_ entry: ParkedWindow, on connected: [Display]) -> Bool {
        guard entry.window.isResponding else { return false }
        let index = windowRecords[entry.window.instanceKey]?.index
        let preferred = index.map { session.windows[$0].placement.monitor }
        guard entry.restore(on: connected, preferred: preferred) else { return false }
        clearParking(for: entry.window)
        return true
    }

    private func recoverParkedWindows(on connected: [Display]) -> Bool {
        guard !checkedForParkedWindows else { return false }
        let saved = session.windows.indices.filter { session.windows[$0].hidden != nil }
        let ids = Set(saved.compactMap { session.windows[$0].instance.split(separator: ":").last.flatMap { CGWindowID($0) } })
        guard !ids.isEmpty else {
            checkedForParkedWindows = true
            return false
        }
        guard let recovered = Windows.visible(on: connected, recovering: ids) else { return false }
        parkedRecoveryAttempts += 1
        let lastAttempt = parkedRecoveryAttempts >= Self.parkedRecoveryLimit
        var moved = false
        var retry = false
        var stuck = 0
        var found: Set<Int> = []
        for window in recovered {
            guard let index = saved.first(where: { session.windows[$0].instance == window.instanceKey }),
                  let hidden = session.windows[index].hidden else { continue }
            found.insert(index)
            let entry = ParkedWindow(window: window.at(hidden.original), hiddenFrame: hidden.parked)
            if window.frame.origin == hidden.parked.origin || entry.isStillHidden(window, on: connected) {
                if !entry.restore(on: connected, preferred: session.windows[index].placement.monitor) {
                    if lastAttempt {
                        // Track it as parked, so a workspace switch, pausing or quitting brings it back.
                        let workspace = session.windows[index].placement.workspace
                        let number = WorkspaceCommand.numbers.contains(workspace) ? workspace : activeWorkspace
                        workspaces[number, default: Workspace()].parked.append(entry)
                        stuck += 1
                    } else {
                        retry = true
                    }
                    continue
                }
                moved = true
            }
            session.windows[index].hidden = nil
        }
        if !retry {
            checkedForParkedWindows = true
            // Windows that no longer exist cannot be recovered.
            for index in saved where !found.contains(index) { session.windows[index].hidden = nil }
        }
        if stuck > 0 { reportIssue(tr("\(stuck) windows could not be shown after the restart.", "\(stuck) Fenster ließen sich nach dem Neustart nicht einblenden.")) }
        saveSession()
        return moved || retry
    }

    @discardableResult
    private func parkAgain(_ window: ManagedWindow, in number: Int, on connected: [Display]) -> Bool {
        guard let index = workspaces[number]?.parked.firstIndex(where: { $0.window.matches(window) }),
              let old = workspaces[number]?.parked[index],
              let entry = window.park(on: connected) else { return false }
        let parked = ParkedWindow(window: old.window, hiddenFrame: entry.hiddenFrame)
        workspaces[number]?.parked[index] = parked
        recordParking(parked)
        return true
    }

    private func followApplicationActivation(
        onscreen: [ManagedWindow], revealed: [(window: ManagedWindow, workspace: Int)]
    ) -> Bool {
        let app = activatedApp
        activatedApp = nil
        guard !focusAfterSwitch else { return false }

        if !revealed.isEmpty {
            let focused = Windows.focused(in: onscreen)
            let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if let destination = revealed.first(where: { $0.window.id == focused?.id })
                ?? revealed.first(where: { $0.window.app.processIdentifier == frontmost }) {
                let alreadyVisible = revealed.filter { $0.workspace == destination.workspace }.map(\.window)
                for entry in revealed where entry.workspace != destination.workspace {
                    parkAgain(entry.window, in: entry.workspace, on: displays)
                }
                return changeWorkspace(to: destination.workspace, moving: nil,
                                       focusing: destination.window, alreadyVisible: alreadyVisible)
            }
            // An app can restore several windows at once, including windows on other workspaces.
            for entry in revealed { parkAgain(entry.window, in: entry.workspace, on: displays) }
            saveSession()
        }

        guard let app, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return false }
        let candidates = WorkspaceCommand.numbers.filter { $0 != activeWorkspace }
        let parked = candidates.flatMap { number in
            (workspaces[number]?.parked ?? []).map { (workspace: number, window: $0.window) }
        }.filter { $0.window.app.processIdentifier == app.processIdentifier && $0.window.exists }
        if let focused = Windows.focused(in: parked.map(\.window)),
           let destination = parked.first(where: { $0.window.matches(focused) }) {
            return changeWorkspace(to: destination.workspace, moving: nil, focusing: focused)
        }
        guard !windows.contains(where: { $0.app.processIdentifier == app.processIdentifier }) else { return false }
        let matches = candidates.compactMap { number -> (workspace: Int, window: ManagedWindow)? in
            guard let workspace = workspaces[number] else { return nil }
            let owned = parked.filter { $0.workspace == number }.map(\.window)
            guard let window = owned.first(where: { candidate in
                workspace.lastFocus.map { $0.matches(candidate) } ?? false
            }) ?? owned.first else { return nil }
            return (number, window)
        }
        guard let destination = matches.first(where: { match in
            workspaces[match.workspace]?.lastFocus?.matches(match.window) == true
        }) ?? matches.first else { return false }
        return changeWorkspace(to: destination.workspace, moving: nil, focusing: destination.window)
    }

    private func updateShortcuts(enabled: Bool) {
        if !enabled {
            shortcuts = nil
            return
        }
        guard shortcuts == nil else { return }
        let registration = GlobalShortcuts { [weak self] command in self?.run(command) }
        shortcuts = registration
        for (shortcut, item) in layoutItems {
            let unavailable = registration.unavailable.contains(.layout(shortcut))
            item.title = shortcut.label + (unavailable ? tr(" (shortcut unavailable)", " (Kürzel nicht verfügbar)") : "")
        }
        let moves = WorkspaceCommand.numbers.filter { registration.unavailable.contains(.workspace(.move($0))) }
        let activations = WorkspaceCommand.numbers.filter { registration.unavailable.contains(.workspace(.activate($0))) }
        workspaceHelp.title = workspaceShortcutLabel
        if !moves.isEmpty { workspaceHelp.title += tr(" · ⌥⌘ taken: ", " · ⌥⌘ belegt: ") + moves.map(String.init).joined(separator: ", ") }
        if !activations.isEmpty { workspaceHelp.title += tr(" · ⌘ taken: ", " · ⌘ belegt: ") + activations.map(String.init).joined(separator: ", ") }
    }

    private func report(_ message: String) {
        guard statusLine.title != message else { return }
        statusLine.title = message
        logger.notice("\(message, privacy: .public)")
        renderWorkspaces()
    }

    private func refresh(force: Bool = false) {
        guard let changed = updateWindows(followActivation: true) else { return }
        apply(force || focusAfterSwitch || floatingAppsChanged ? Set(displays.map(\.id)) : changed)
        floatingAppsChanged = false
        if focusAfterSwitch {
            let last = workspaces[activeWorkspace]?.lastFocus
            let focused = last.flatMap { window in windows.first { $0.matches(window) } }
            if focused != nil || returningWindows.isEmpty {
                focusAfterSwitch = false
                (focused ?? windows.first)?.focus()
            }
        }
        retryStuckWindows()
        showReopenedApp()
    }

    /// Windows of the active workspace that could not be brought back are retried, first every second
    /// and then less often, until their app responds again.
    private func retryStuckWindows() {
        let now = ProcessInfo.processInfo.systemUptime
        guard workspaces[activeWorkspace]?.parked.isEmpty == false,
              now >= nextActiveRestore else { return }
        activeRestoreRetries += 1
        nextActiveRestore = now + (activeRestoreRetries < 5 ? 1 : 10)
        restoreWorkspace(activeWorkspace, focusing: false)
    }

    private func apply(_ displayIDs: Set<CGDirectDisplayID>) {
        let byID = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        ManagedWindow.forgetSettled(keeping: Set(byID.keys).union(heldMissing.keys))
        let reported = constrainedApps.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        for id in displayIDs {
            guard let state = states[id] else { continue }
            // A briefly missing window keeps its tile, so the others do not move in the meantime.
            let tiled = state.order.compactMap { byID[$0] ?? heldMissing[$0] }.filter { !isFloating($0) }
            let frames = state.layout.frames(count: tiled.count, in: state.workArea, gap: gap)
            var constrained: Set<String> = []
            for (window, frame) in zip(tiled, frames) where byID[window.id] != nil && !window.move(to: frame) {
                constrained.insert(window.app.localizedName ?? window.appKey ?? tr("An app", "Eine App"))
            }
            constrainedApps[id] = constrained.isEmpty ? nil : constrained
        }
        constrainedApps = constrainedApps.filter { id, _ in displays.contains { $0.id == id } }
        let apps = constrainedApps.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        guard apps != reported else { return }
        reportIssue(apps.isEmpty ? nil : apps.sorted().joined(separator: ", ")
            + tr(": window is larger than its tile (minimum size of the app)", ": Fenster ist größer als seine Kachel (Mindestgröße der App)"))
    }

    /// Runs a shortcut, menu or click command. While windows are still settling after a Space or
    /// workspace change, the command waits and runs afterwards instead of being dropped.
    private func run(_ command: Command, on displayID: CGDirectDisplayID? = nil) {
        guard deferredCommands.isEmpty, let changed = updateWindows() else {
            deferCommand(command, on: displayID)
            return
        }
        execute(command, on: displayID, changed: changed)
    }

    private func execute(_ command: Command, on displayID: CGDirectDisplayID?, changed: Set<CGDirectDisplayID>) {
        switch command {
        case .layout(let shortcut): performLayout(shortcut, on: displayID, changed: changed)
        case .workspace(.activate(let number)): switchWorkspace(to: number, movingFocused: false, changed: changed)
        case .workspace(.move(let number)): switchWorkspace(to: number, movingFocused: true, changed: changed)
        }
    }

    private func deferCommand(_ command: Command, on displayID: CGDirectDisplayID?) {
        // Without access or while paused there is nothing to wait for.
        guard AXIsProcessTrusted(), !paused else {
            deferredCommands.removeAll()
            return
        }
        let deadline = ProcessInfo.processInfo.systemUptime + Self.deferredCommandLimit
        deferredCommands.append((command, displayID, deadline))
        scheduleDeferredCommands()
    }

    private func scheduleDeferredCommands() {
        guard !deferredRetryScheduled else { return }
        deferredRetryScheduled = true
        let wait = max(0.03, settleUntil - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            deferredRetryScheduled = false
            runDeferredCommands()
        }
    }

    private func runDeferredCommands() {
        let now = ProcessInfo.processInfo.systemUptime
        let count = deferredCommands.count
        deferredCommands.removeAll { $0.deadline < now }
        if deferredCommands.count < count {
            reportIssue(tr("Shortcut skipped: windows did not settle in time", "Kürzel übersprungen: Fenster kamen nicht rechtzeitig zur Ruhe"))
        }
        guard !deferredCommands.isEmpty else { return }
        guard AXIsProcessTrusted(), !paused else {
            deferredCommands.removeAll()
            return
        }
        guard let changed = updateWindows() else {
            scheduleDeferredCommands()
            return
        }
        let next = deferredCommands.removeFirst()
        execute(next.command, on: next.displayID, changed: changed)
        if !deferredCommands.isEmpty { scheduleDeferredCommands() }
    }

    private func switchWorkspace(to number: Int, movingFocused: Bool, changed: Set<CGDirectDisplayID>) {
        if number == activeWorkspace {
            apply(changed)
            if !movingFocused, workspaces[number]?.parked.isEmpty == false {
                activeRestoreRetries = 0
                restoreWorkspace(number)
            }
            return
        }

        let moving = movingFocused ? Windows.focused(in: windows) : nil
        if movingFocused && moving == nil {
            reportIssue(tr("No managed window has focus", "Kein verwaltetes Fenster fokussiert"))
            apply(changed)
            return
        }
        if !changeWorkspace(to: number, moving: moving, focusing: moving) {
            apply(changed)
        }
    }

    private func changeWorkspace(
        to number: Int, moving: ManagedWindow?, focusing target: ManagedWindow?, alreadyVisible: [ManagedWindow] = []
    ) -> Bool {
        let started = ProcessInfo.processInfo.systemUptime
        let outgoing = windows.filter { $0.id != moving?.id }
        let focused = Windows.focused(in: outgoing)
        changingWorkspace = true
        defer { changingWorkspace = false }
        activatedApp = nil
        var parked: [ParkedWindow] = []
        for window in outgoing {
            guard let entry = window.park(on: displays) else {
                // Bring back what was already parked. Windows that fail are retried on later refreshes.
                workspaces[activeWorkspace, default: Workspace()].parked += parked
                activeRestoreRetries = 0
                let failed = restoreWorkspace(activeWorkspace, focusing: false)
                reportIssue(tr("A window could not be hidden. The workspace stays active.",
                               "Ein Fenster ließ sich nicht ausblenden. Arbeitsfläche bleibt aktiv.")
                    + (failed > 0 ? tr(" \(failed) windows are shown again.", " \(failed) Fenster werden erneut eingeblendet.") : ""))
                return false
            }
            recordParking(entry)
            parked.append(entry)
        }

        workspaces[activeWorkspace, default: Workspace()].parked += parked
        workspaces[activeWorkspace]?.lastFocus = focused ?? outgoing.first
        if let moving {
            states[moving.displayID]?.order.removeAll { $0 == moving.id }
            let display = displays.first { $0.id == moving.displayID }
            let layout = display.flatMap { session.layouts[number]?[$0.persistentID] } ?? Layout()
            workspaces[number, default: Workspace()].displays[moving.displayID, default: DisplayState(layout: layout)].order.append(moving.id)
            if let index = windowRecords[moving.instanceKey]?.index {
                session.windows[index].placement.workspace = number
                session.windows[index].placement.order = Int.max
                if let app = moving.appKey { session.apps[app] = session.windows[index].placement }
            }
        }
        if let target { workspaces[number, default: Workspace()].lastFocus = target }

        activeWorkspace = number
        activeRestoreRetries = 0
        saveSession()
        windows = alreadyVisible + (moving.map { [$0] } ?? [])
        restoreWorkspace(number, alreadyVisible: alreadyVisible)
        let milliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        logger.notice("Workspace \(number, privacy: .public) active, \(parked.count, privacy: .public) windows parked in \(milliseconds, privacy: .public) ms")
        renderWorkspaces()
        return true
    }

    @discardableResult
    private func restoreWorkspace(_ number: Int, alreadyVisible: [ManagedWindow] = [], focusing: Bool = true) -> Int {
        let parked = workspaces[number]?.parked ?? []
        var failed: [ParkedWindow] = []
        for entry in parked where entry.window.exists {
            if alreadyVisible.contains(where: { $0.matches(entry.window) }) || restore(entry, on: displays) {
                clearParking(for: entry.window)
                returningWindows.append(entry.window)
            } else {
                failed.append(entry)
            }
        }
        workspaces[number, default: Workspace()].parked = failed
        saveSession()
        reportIssue(failed.isEmpty ? nil : notResponding(failed)
            ?? tr("A window could not be shown. Click the number again.", "Fenster ließ sich nicht einblenden. Erneut auf die Zahl klicken."))
        if focusing { focusAfterSwitch = true }
        finishReturningBy = ProcessInfo.processInfo.systemUptime + 0.35
        settleUntil = ProcessInfo.processInfo.systemUptime + 0.06
        scheduleWorkspaceRefresh()
        return failed.count
    }

    private func scheduleWorkspaceRefresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.refresh() }
    }

    private func reportIssue(_ issue: String?) {
        issueLine.title = issue ?? ""
        issueLine.isHidden = issue == nil
        if let issue { logger.error("\(issue, privacy: .public)") }
    }

    private func performLayout(_ shortcut: Shortcut, on displayID: CGDirectDisplayID?, changed scanned: Set<CGDirectDisplayID>) {
        var changed = scanned
        defer { apply(changed) }
        let focused = Windows.focused(in: windows)
        let pointer = CGEvent(source: nil)?.location
        let pointerDisplay = displays.first { display in pointer.map { display.bounds.contains($0) } ?? false }
        guard let id = displayID ?? focused?.displayID ?? pointerDisplay?.id ?? displays.first?.id,
              var state = states[id] else { return }
        let floating = Set(windows.filter { isFloating($0) }.map(\.id))
        // Windows that are still on their way back from a workspace switch are not tiled yet.
        let tiled = Set(windows.filter { !isFloating($0) }.map(\.id))

        switch shortcut {
        case .next, .previous:
            guard !state.order.isEmpty else { return }
            let current = focused.flatMap { state.order.firstIndex(of: $0.id) }
            let offset = shortcut == .next ? 1 : -1
            let start = current ?? (shortcut == .next ? -1 : 0)
            let target = (start + offset + state.order.count) % state.order.count
            windows.first { $0.id == state.order[target] }?.focus()
            return
        case .promote:
            guard let focused, !floating.contains(focused.id),
                  let index = state.order.firstIndex(of: focused.id),
                  let main = state.order.firstIndex(where: { !floating.contains($0) }),
                  index != main else { return }
            state.order.remove(at: index)
            state.order.insert(focused.id, at: main)
        case .swap:
            let tiled = state.order.indices.filter { !floating.contains(state.order[$0]) }
            guard tiled.count >= 2 else { return }
            state.order.swapAt(tiled[0], tiled[1])
        case .shrink:
            state.layout.adjustMain(by: -5)
        case .grow:
            state.layout.adjustMain(by: 5)
        case .rotate:
            state.order = TileOrder.rotated(state.order, isTiled: tiled.contains)
        case .moveUp, .moveDown:
            guard let focused, let order = TileOrder.moved(
                focused.id, by: shortcut == .moveUp ? -1 : 1, in: state.order, isTiled: tiled.contains
            ) else { return }
            state.order = order
        case .turn:
            state.layout.rotate()
        case .mirror:
            state.layout.mirror()
        case .cycleLayout:
            state.layout.cycleKind()
        }
        states[id] = state
        changed.insert(id)
        if let display = displays.first(where: { $0.id == id }) {
            session.layouts[activeWorkspace, default: [:]][display.persistentID] = state.layout
        }
        recordCurrentPlacements()
    }
}

let app = NSApplication.shared
let delegate = TilingApp()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
