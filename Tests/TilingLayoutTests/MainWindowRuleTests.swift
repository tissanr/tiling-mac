import Foundation
import TilingLayout
import XCTest

final class MainWindowRuleTests: XCTestCase {
    private let teams = "com.microsoft.teams2"

    func testMatchesAppAndTitle() {
        let any = MainWindowRule(app: "Com.Microsoft.Teams2", appName: "Microsoft Teams", match: .any)
        XCTAssertTrue(any.matches(app: teams, title: nil))
        XCTAssertFalse(any.matches(app: "com.apple.terminal", title: "Besprechung"))

        let contains = MainWindowRule(app: teams, appName: "Microsoft Teams", match: .contains, text: "besprechung")
        XCTAssertTrue(contains.matches(app: teams, title: "Besprechung mit Anna"))
        XCTAssertFalse(contains.matches(app: teams, title: "Chat | Team"))

        let excludes = MainWindowRule(app: teams, appName: "Microsoft Teams", match: .excludes, text: "@")
        XCTAssertTrue(excludes.matches(app: teams, title: "Weekly | Microsoft Teams"))
        XCTAssertFalse(excludes.matches(app: teams, title: "Chat | Team | someone@example.com"))
    }

    func testEmptyTextMatchesEveryWindow() {
        let rule = MainWindowRule(app: teams, appName: "Microsoft Teams", match: .excludes, text: "")
        XCTAssertEqual(rule.match, .any)
        XCTAssertTrue(rule.matches(app: teams, title: "Chat"))
    }

    func testOnlyArrivalsArePromoted() {
        let order = [1, 2, 3, 4, 5]
        XCTAssertEqual(MainWindowRule.promoted(order, arrivals: [4, 5], isMain: { $0 >= 4 }), [4, 5, 1, 2, 3])
        // A matching window that was already tiled keeps the place it was given.
        XCTAssertEqual(MainWindowRule.promoted(order, arrivals: [5], isMain: { $0 == 3 }), order)
        XCTAssertEqual(MainWindowRule.promoted(order, arrivals: [9], isMain: { _ in true }), order)
    }

    func testCoding() throws {
        let rule = MainWindowRule(app: teams, appName: "Microsoft Teams", match: .contains, text: "Besprechung")
        let data = try JSONEncoder().encode([rule])
        XCTAssertEqual(try JSONDecoder().decode([MainWindowRule].self, from: data), [rule])
    }
}
