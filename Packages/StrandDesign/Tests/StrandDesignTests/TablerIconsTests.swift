import XCTest
@testable import StrandDesign

final class TablerIconsTests: XCTestCase {
    /// A mapped name with no asset draws an empty space, so every entry needs its symbol.
    func testEveryMappedIconHasASymbol() {
        let assets = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/StrandDesign/Resources/TablerIcons.xcassets")
        for name in Set(TablerIcons.map.values) {
            let svg = assets.appendingPathComponent("tabler.\(name).symbolset/\(name).svg")
            XCTAssertTrue(FileManager.default.fileExists(atPath: svg.path), "Missing symbol for \(name)")
        }
    }
}
