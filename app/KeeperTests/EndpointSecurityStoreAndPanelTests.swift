import XCTest
import SQLite3
@testable import Keeper

final class EndpointSecurityStoreAndPanelTests: XCTestCase {
    func testStoreAcceptsCRecordWithAppNameAndKeepsNullRows() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        let withApp = EventRow(
            id: UUID().uuidString,
            path: "/Users/test/Documents/file.txt",
            eventTime: 10,
            eventKind: ChangeEventKind.modified.rawValue,
            sizeBytesAfter: 20,
            sizeChange: 5,
            appName: "TextEdit",
            recordedAt: 11
        )
        let nullApp = EventRow(
            id: UUID().uuidString,
            path: "/Users/test/Documents/old.txt",
            eventTime: 9,
            eventKind: ChangeEventKind.created.rawValue,
            sizeBytesAfter: 1,
            sizeChange: nil,
            appName: nil,
            recordedAt: 9
        )

        try store.insertBatch(events: [withApp, nullApp], noiseCounts: [])

        let rows = try store.fetchEvents(limit: 10)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first(where: { $0.id == withApp.id })?.appName, "TextEdit")
        XCTAssertNil(rows.first(where: { $0.id == nullApp.id })?.appName)
        XCTAssertEqual(try store.journalMode().lowercased(), "wal")
    }

    func testDatabaseMigratesToV4AndKeepsEventAppName() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        // S10b added v4 snapshot tables; S12 added v5 conversation history. Existing S9 event/app_name data remains valid.
        XCTAssertEqual(StoreSchema.currentVersion, 5)
        let maxVersion = try store.withDatabase { db -> Int in
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            sqlite3_prepare_v2(db, "SELECT MAX(version) FROM schema_migrations;", -1, &stmt, nil)
            if sqlite3_step(stmt) == SQLITE_ROW { return Int(sqlite3_column_int(stmt, 0)) }
            return -1
        }
        XCTAssertEqual(maxVersion, 5)
        XCTAssertTrue(try store.tableExists("events"))
        XCTAssertTrue(try store.tableExists("system_snapshots"))
        XCTAssertTrue(try store.tableExists("system_snapshot_top_apps"))
    }

    func testSightPanelShowsLevelAndCNotActiveLimit() {
        let suite = "keeper.test.s9.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PermissionPreferences(defaults: defaults)
        let checker = StubChecker(isGranted: true)
        let vm = WhatKeeperCannotSeeViewModel(
            preferences: prefs,
            checker: checker,
            watchLevelStatus: WatchLevelStatus()
        )
        XCTAssertEqual(vm.levelRowText, "Level: Level B (FSEvents)")
        XCTAssertTrue(vm.watchLevelStatusLine.contains("Level B (FSEvents)"))
        XCTAssertTrue(vm.appNameLimitText.contains("writing app name is not recorded"))
        XCTAssertTrue(vm.neverClaimFullSightText.contains("never claims full sight"))
    }

    func testSightPanelShowsCActiveLimitWhenCIsActive() {
        let suite = "keeper.test.s9.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PermissionPreferences(defaults: defaults)
        let checker = StubChecker(isGranted: true)
        let c = WatchLevelStatus(activation: EndpointSecurityActivationState(extensionInstalled: true, userApproved: true, fullDiskAccessGranted: true, esClientStarted: true, esClientError: nil))
        let vm = WhatKeeperCannotSeeViewModel(preferences: prefs, checker: checker, watchLevelStatus: c)
        XCTAssertEqual(vm.levelRowText, "Level: Level C (Endpoint Security)")
        XCTAssertTrue(vm.appNameLimitText.contains("may not include an app name"))
    }

    private struct StubChecker: FullDiskAccessChecking {
        let isGranted: Bool
        func check() -> FullDiskAccessCheckResult { FullDiskAccessCheckResult(isGranted: isGranted, probedPath: nil) }
    }
}
