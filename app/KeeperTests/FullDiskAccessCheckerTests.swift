import XCTest
@testable import Keeper

final class FullDiskAccessCheckerTests: XCTestCase {
    func testGrantedWhenProtectedProbeReadable() {
        let checker = FullDiskAccessChecker(probePaths: ["/tmp/a", "/tmp/b"]) { path in
            path == "/tmp/b"
        }
        let result = checker.check()
        XCTAssertTrue(result.isGranted)
        XCTAssertEqual(result.probedPath, PermissionPreferences.normalize(path: "/tmp/b"))
    }

    func testDeniedWhenProtectedProbeUnreadable() {
        let checker = FullDiskAccessChecker(probePaths: ["/tmp/a", "/tmp/b"]) { _ in false }
        let result = checker.check()
        XCTAssertFalse(result.isGranted)
        XCTAssertNil(result.probedPath)
    }
}
