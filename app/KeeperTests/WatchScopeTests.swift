import XCTest
@testable import Keeper

final class WatchScopeTests: XCTestCase {
    func testIncludesHomeAndTempRoots() {
        let scope = WatchScope.levelB(
            homeDirectory: "/Users/test",
            temporaryDirectory: "/private/var/folders/ab/cdefgh/T/",
            fileManager: .default,
            darwinUserTempDirectory: nil
        )

        XCTAssertTrue(scope.roots.contains(WatchScope.canonicalPath("/Users/test")))
        XCTAssertTrue(scope.roots.contains(WatchScope.canonicalPath("/private/var/folders/ab/cdefgh")))
    }

    func testDedupesCanonicalRoots() {
        let scope = WatchScope.levelB(
            homeDirectory: "/Users/test/",
            temporaryDirectory: "/Users/test/tmp/",
            fileManager: .default,
            darwinUserTempDirectory: nil
        )

        // Home already covers /Users/test/tmp, so only home should remain.
        XCTAssertEqual(scope.roots, [WatchScope.canonicalPath("/Users/test")])
    }
}
