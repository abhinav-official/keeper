import XCTest
@testable import Keeper

final class WhatKeeperCannotSeeViewModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "WhatKeeperCannotSeeViewModelTests.\(UUID().uuidString)"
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

    func testTogglePauseUpdatesPreference() {
        let prefs = PermissionPreferences(defaults: defaults)
        prefs.hasCompletedFirstRun = true
        prefs.scopeMode = .pickedFolders
        prefs.pickedFolderPaths = ["/tmp/keeper-folder"]
        var policyChanges = 0

        let model = WhatKeeperCannotSeeViewModel(
            preferences: prefs,
            checker: FullDiskAccessChecker(probePaths: ["/nope"]) { _ in false },
            onPolicyChanged: { policyChanges += 1 }
        )

        let path = PermissionPreferences.normalize(path: "/tmp/keeper-folder")
        XCTAssertTrue(model.managedFolders.contains(where: { $0.path == path && !$0.isPaused }))
        model.togglePause(for: path)

        XCTAssertTrue(prefs.pausedFolderPaths.contains(path))
        XCTAssertEqual(policyChanges, 1)
        XCTAssertTrue(model.managedFolders.contains(where: { $0.path == path && $0.isPaused }))
    }

    func testExcludeAddRemoveUpdatesRows() {
        let prefs = PermissionPreferences(defaults: defaults)
        prefs.hasCompletedFirstRun = true
        prefs.scopeMode = .pickedFolders
        let model = WhatKeeperCannotSeeViewModel(
            preferences: prefs,
            checker: FullDiskAccessChecker(probePaths: ["/nope"]) { _ in false }
        )

        model.newExcludedPath = "/tmp/secret"
        model.addExcludedPath()
        XCTAssertEqual(prefs.excludedPaths, [PermissionPreferences.normalize(path: "/tmp/secret")])
        XCTAssertEqual(model.excludedPaths, [PermissionPreferences.normalize(path: "/tmp/secret")])

        model.removeExcludedPath(PermissionPreferences.normalize(path: "/tmp/secret"))
        XCTAssertEqual(prefs.excludedPaths, [])
        XCTAssertEqual(model.excludedPaths, [])
    }

    func testRevokedStateStopsWatchSignal() {
        let prefs = PermissionPreferences(defaults: defaults)
        prefs.hasCompletedFirstRun = true
        prefs.scopeMode = .fullDiskAccess
        var revocations = 0

        let model = WhatKeeperCannotSeeViewModel(
            preferences: prefs,
            checker: FullDiskAccessChecker(probePaths: ["/nope"]) { _ in false },
            onRevocationDetected: { revocations += 1 }
        )

        XCTAssertEqual(model.state, .revokedFullDiskAccess)
        XCTAssertGreaterThanOrEqual(revocations, 1)
    }
}
