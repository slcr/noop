import XCTest
@testable import WhoopProtocol

/// Pins the version comparison behind "Check for updates" — headline being the string-compare trap
/// (`1.40` > `1.39`, `1.10` > `1.9`), plus the demo suffix and a leading "v".
final class VersionCheckTests: XCTestCase {

    func testNewer() {
        XCTAssertTrue(VersionCheck.isNewer("1.40", than: "1.39"))   // the trap: "1.40" < "1.39" as strings
        XCTAssertTrue(VersionCheck.isNewer("1.10", than: "1.9"))    // and "1.10" < "1.9" as strings
        XCTAssertTrue(VersionCheck.isNewer("2.0", than: "1.39"))
        XCTAssertTrue(VersionCheck.isNewer("1.39.1", than: "1.39"))
        XCTAssertTrue(VersionCheck.isNewer("v1.40", than: "1.39"))
    }

    func testNotNewer() {
        XCTAssertFalse(VersionCheck.isNewer("1.39", than: "1.39"))      // equal
        XCTAssertFalse(VersionCheck.isNewer("1.38", than: "1.39"))
        XCTAssertFalse(VersionCheck.isNewer("1.9", than: "1.10"))
        XCTAssertFalse(VersionCheck.isNewer("1.39-demo", than: "1.39"))
        XCTAssertFalse(VersionCheck.isNewer("garbage", than: "1.39"))   // unparseable → no false alarm
    }

    func testReleaseBuildDecidesATie() {
        XCTAssertTrue(VersionCheck.isNewer("v12.1.0-b3528", than: "12.1.0-b3527"))
        XCTAssertTrue(VersionCheck.isNewer("12.1.0-b10000", than: "12.1.0-b9999"))
        XCTAssertFalse(VersionCheck.isNewer("12.1.0-b3527", than: "12.1.0-b3527"))
        XCTAssertFalse(VersionCheck.isNewer("12.1.0-b3526", than: "12.1.0-b3527"))
        // The version still wins over the build.
        XCTAssertTrue(VersionCheck.isNewer("12.2.0-b1", than: "12.1.0-b3527"))
        XCTAssertFalse(VersionCheck.isNewer("12.0.0-b9999", than: "12.1.0-b3527"))
        // A build from Xcode has no release number, so the same version is not called newer.
        XCTAssertFalse(VersionCheck.isNewer("12.1.0-b3528", than: "12.1.0"))
        XCTAssertFalse(VersionCheck.isNewer("12.1.0-beta", than: "12.1.0-b3527"))
    }
}
