import XCTest
@testable import Keeper

final class WatchPolicyTests: XCTestCase {
    func testExcludedPathWritesNoRecord() {
        let policy = WatchPolicy(
            scopeMode: .fullDiskAccess,
            allowedRoots: ["/Users/test"],
            pausedFolderPaths: [],
            excludedPaths: ["/Users/test/Secret"]
        )
        XCTAssertFalse(policy.allows(path: "/Users/test/Secret/file.txt"))
    }

    func testPausedFolderBlocksDescendantPath() {
        let policy = WatchPolicy(
            scopeMode: .fullDiskAccess,
            allowedRoots: ["/Users/test"],
            pausedFolderPaths: ["/Users/test/Paused"],
            excludedPaths: []
        )
        XCTAssertFalse(policy.allows(path: "/Users/test/Paused/sub/file.txt"))
        XCTAssertTrue(policy.allows(path: "/Users/test/Other/file.txt"))
    }

    func testAllowedPathPasses() {
        let policy = WatchPolicy(
            scopeMode: .fullDiskAccess,
            allowedRoots: ["/Users/test"],
            pausedFolderPaths: [],
            excludedPaths: []
        )
        XCTAssertTrue(policy.allows(path: "/Users/test/Documents/file.txt"))
    }

    func testPickedScopeBlocksOutsideRoot() {
        let root = PermissionPreferences.normalize(path: "/tmp/keeper-picked")
        let policy = WatchPolicy(
            scopeMode: .pickedFolders,
            allowedRoots: [root],
            pausedFolderPaths: [],
            excludedPaths: []
        )
        XCTAssertTrue(policy.allows(path: root + "/inside.txt"))
        XCTAssertFalse(policy.allows(path: PermissionPreferences.normalize(path: "/tmp/other/inside.txt")))
    }
}
