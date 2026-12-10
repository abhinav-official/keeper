import XCTest
@testable import Keeper

final class PermissionPreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "PermissionPreferencesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            defaults.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaultsToFirstRunIncomplete() {
        let prefs = PermissionPreferences(defaults: defaults)
        XCTAssertFalse(prefs.hasCompletedFirstRun)
        XCTAssertEqual(prefs.scopeMode, .fullDiskAccess)
        XCTAssertEqual(prefs.pickedFolderPaths, [])
        XCTAssertEqual(prefs.pausedFolderPaths, [])
        XCTAssertEqual(prefs.excludedPaths, [])
    }

    func testRoundTripScopePauseExclude() {
        let prefs = PermissionPreferences(defaults: defaults)
        prefs.hasCompletedFirstRun = true
        prefs.scopeMode = .pickedFolders
        prefs.pickedFolderPaths = ["/tmp/A", "/tmp/A", "/tmp/B/"]
        prefs.pausedFolderPaths = ["/tmp/B"]
        prefs.excludedPaths = ["/tmp/C", "/tmp/C"]

        XCTAssertTrue(prefs.hasCompletedFirstRun)
        XCTAssertEqual(prefs.scopeMode, .pickedFolders)
        XCTAssertEqual(prefs.pickedFolderPaths, PermissionPreferences.normalize(paths: ["/tmp/A", "/tmp/B"]))
        XCTAssertEqual(prefs.pausedFolderPaths, [PermissionPreferences.normalize(path: "/tmp/B")])
        XCTAssertEqual(prefs.excludedPaths, [PermissionPreferences.normalize(path: "/tmp/C")])
    }

    func testPauseToggleAndExcludeRemove() {
        let prefs = PermissionPreferences(defaults: defaults)
        prefs.setPaused(true, for: "/tmp/A")
        XCTAssertEqual(prefs.pausedFolderPaths, [PermissionPreferences.normalize(path: "/tmp/A")])
        prefs.setPaused(false, for: "/tmp/A")
        XCTAssertEqual(prefs.pausedFolderPaths, [])

        prefs.addExcludedPath("/tmp/X")
        prefs.addExcludedPath("/tmp/X")
        let normalizedX = PermissionPreferences.normalize(path: "/tmp/X")
        XCTAssertEqual(prefs.excludedPaths, [normalizedX])
        prefs.removeExcludedPath(normalizedX)
        XCTAssertEqual(prefs.excludedPaths, [])
    }
}
