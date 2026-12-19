import XCTest
@testable import Strand

final class TabSwipeTests: XCTestCase {
    func testMainTabsHaveStableStackIndices() {
        XCTAssertEqual(MainTab.allCases, [.today, .trends, .coach, .sleep, .more])
        XCTAssertEqual(MainTab.allCases.map(\.rawValue), Array(MainTab.allCases.indices))
    }

    func testSwipeMovesOneTabAndStopsAtEdges() {
        let tabs: [MainTab] = [.today, .trends, .sleep, .more]
        XCTAssertEqual(MainTab.today.adjacent(forward: false), .today)
        XCTAssertEqual(MainTab.more.adjacent(forward: true), .more)
        for (left, right) in zip(tabs, tabs.dropFirst()) {
            XCTAssertEqual(left.adjacent(forward: true), right)
            XCTAssertEqual(right.adjacent(forward: false), left)
        }
    }
}
