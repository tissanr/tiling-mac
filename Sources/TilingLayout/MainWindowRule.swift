/// Windows that take the main tile when they appear, for example the window of a Teams call.
public struct MainWindowRule: Codable, Equatable, Hashable {
    public enum Match: String, Codable, CaseIterable {
        /// Every window of the app.
        case any
        /// The window title contains the text.
        case contains
        /// The window title does not contain the text, for example every window but the app's main window.
        case excludes
    }

    /// Lowercased bundle identifier of the app.
    public var app: String
    /// Name of the app, for the menu.
    public var appName: String
    public var match: Match
    public var text: String

    public init(app: String, appName: String, match: Match, text: String = "") {
        self.app = app.lowercased()
        self.appName = appName
        self.match = text.isEmpty ? .any : match
        self.text = self.match == .any ? "" : text
    }

    public func matches(app: String?, title: String?) -> Bool {
        guard app?.lowercased() == self.app else { return false }
        let title = title ?? ""
        switch match {
        case .any: return true
        case .contains: return title.localizedCaseInsensitiveContains(text)
        case .excludes: return !title.localizedCaseInsensitiveContains(text)
        }
    }

    public var summary: String {
        switch match {
        case .any: return "\(appName): alle Fenster"
        case .contains: return "\(appName): Titel enthält „\(text)“"
        case .excludes: return "\(appName): Titel enthält nicht „\(text)“"
        }
    }

    /// Moves the windows that just appeared and match a rule to the front, keeping their order.
    public static func promoted<T: Equatable>(_ order: [T], arrivals: [T], isMain: (T) -> Bool) -> [T] {
        let front = arrivals.filter { order.contains($0) && isMain($0) }
        guard !front.isEmpty else { return order }
        return front + order.filter { !front.contains($0) }
    }
}
