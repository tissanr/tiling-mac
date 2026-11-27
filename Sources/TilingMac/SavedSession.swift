import Foundation
import OSLog
import TilingLayout

struct SavedSession: Codable, Equatable {
    struct Placement: Codable, Equatable {
        var workspace: Int
        var monitor: String
        var order: Int
    }

    struct Window: Codable, Equatable {
        let app: String
        var instance: String
        var fingerprint: String?
        var placement: Placement
        var hidden: Hidden?
    }

    struct Hidden: Codable, Equatable {
        let original: CGRect
        let parked: CGRect
    }

    static let key = "savedSession"
    static let unreadableKey = "savedSession.unreadable"
    /// Entries of windows that are not open right now, kept per app so a relaunched app finds its windows again.
    static let dormantLimit = 30
    var activeWorkspace = 1
    var layouts: [Int: [String: Layout]] = [:]
    var windows: [Window] = []
    var apps: [String: Placement] = [:]

    static func load() -> SavedSession {
        guard let data = UserDefaults.standard.data(forKey: key) else { return Self() }
        do {
            return try JSONDecoder().decode(Self.self, from: data)
        } catch {
            // Keep the unreadable data instead of overwriting it with the next save.
            UserDefaults.standard.set(data, forKey: unreadableKey)
            Logger(subsystem: "local.tilingmac.app", category: "Session").error(
                "Gespeicherte Arbeitsflächen nicht lesbar, Sicherung unter \(unreadableKey, privacy: .public): \(String(describing: error), privacy: .public)"
            )
            return Self()
        }
    }

    /// The process part of an instance key (`pid:launch:window`).
    static func process(of instance: String) -> Substring {
        instance.lastIndex(of: ":").map { instance[..<$0] } ?? Substring(instance)
    }

    func index(ofApp app: String, instance: String, fingerprint: String?, excluding claimed: Set<Int>) -> Int? {
        if let exact = windows.firstIndex(where: { $0.app == app && $0.instance == instance }) {
            return exact
        }
        guard let fingerprint else { return nil }
        // Only windows of an earlier run of the app can come back under a new window number.
        // A new window in the same run is really new, even if its title matches a closed one.
        let process = Self.process(of: instance)
        return windows.indices.reversed().first { index in
            let saved = windows[index]
            return !claimed.contains(index) && saved.app == app && saved.fingerprint == fingerprint
                && Self.process(of: saved.instance) != process
        }
    }

    /// Removes the `closed` entries and all but the newest `dormantLimit` unbound entries per app.
    /// Returns the new index of every kept entry, or nil when nothing changed.
    mutating func prune(closed: Set<Int>, live: Set<Int>, dormantLimit: Int = Self.dormantLimit) -> [Int: Int]? {
        var keep = windows.indices.map { !closed.contains($0) }
        var dormant: [String: Int] = [:]
        for index in windows.indices.reversed() where keep[index] && !live.contains(index) {
            dormant[windows[index].app, default: 0] += 1
            if dormant[windows[index].app]! > dormantLimit { keep[index] = false }
        }
        guard keep.contains(false) else { return nil }
        var mapping: [Int: Int] = [:]
        var kept: [Window] = []
        for (index, window) in windows.enumerated() where keep[index] {
            mapping[index] = kept.count
            kept.append(window)
        }
        windows = kept
        return mapping
    }

    func save() throws {
        UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.key)
    }
}
