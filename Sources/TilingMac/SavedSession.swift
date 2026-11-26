import Foundation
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
    var activeWorkspace = 1
    var layouts: [Int: [String: Layout]] = [:]
    var windows: [Window] = []
    var apps: [String: Placement] = [:]

    static func load() -> SavedSession {
        guard let data = UserDefaults.standard.data(forKey: key),
              let session = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return session
    }

    func index(ofApp app: String, instance: String, fingerprint: String?, excluding claimed: Set<Int>) -> Int? {
        if let exact = windows.firstIndex(where: { $0.app == app && $0.instance == instance }) {
            return exact
        }
        guard let fingerprint else { return nil }
        return windows.indices.reversed().first { index in
            let saved = windows[index]
            return !claimed.contains(index) && saved.app == app && saved.fingerprint == fingerprint
        }
    }

    func save() throws {
        UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.key)
    }
}
