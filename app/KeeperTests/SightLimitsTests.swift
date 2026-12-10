import XCTest
@testable import Keeper

final class SightLimitsTests: XCTestCase {
    func testIncludesSIPPathsFirst() {
        let rows = SightLimits.systemClosedRows()
        XCTAssertFalse(rows.isEmpty)
        XCTAssertEqual(rows.prefix(4).map(\.path), ["/System", "/usr", "/bin", "/sbin"])
        XCTAssertTrue(rows.contains(where: { $0.kind == .sipProtected && $0.reason.contains("System Integrity Protection") }))
    }

    func testNeverClaimsFullSightCopyKeys() {
        let prefs = PermissionPreferences(defaults: UserDefaults(suiteName: "SightLimitsTests.\(UUID().uuidString)")!)
        let model = WhatKeeperCannotSeeViewModel(preferences: prefs, checker: FullDiskAccessChecker(probePaths: ["/nope"]) { _ in false })
        let text = model.neverClaimFullSightText.lowercased()
        XCTAssertTrue(text.contains("never claims full sight"))
        XCTAssertFalse(text.contains("can see everything"))
    }
}
