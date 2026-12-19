import XCTest
@testable import StrandDesign

final class DayCycleSceneTests: XCTestCase {
    func testDarkSkiesAreExactlyDuskAndNight() {
        for hour in 0..<24 {
            let dark = ["sceneDusk", "sceneNight"].contains(DayCycleScene.assetName(hour: hour))
            XCTAssertEqual(DayCycleScene.isDark(hour: hour), dark, "hour \(hour)")
        }
    }

    func testHoursOutsideTheDayWrap() {
        XCTAssertEqual(DayCycleScene.assetName(hour: -1), DayCycleScene.assetName(hour: 23))
        XCTAssertEqual(DayCycleScene.assetName(hour: 36), DayCycleScene.assetName(hour: 12))
    }
}
