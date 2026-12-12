import XCTest
@testable import Keeper

final class WatchLevelTests: XCTestCase {
    func testDefaultIsLevelBNoFakeApproval() {
        let status = WatchLevelStatus()
        XCTAssertEqual(status.activeLevel, .levelB_FSEvents)
        XCTAssertNil(status.appleEntitlementApproved)
        XCTAssertFalse(status.activation.canUseLevelC)
    }

    func testCActiveOnlyWhenAllChecksPass() {
        let full = EndpointSecurityActivationState(
            extensionInstalled: true,
            userApproved: true,
            fullDiskAccessGranted: true,
            esClientStarted: true,
            esClientError: nil
        )
        XCTAssertEqual(full.activeLevel, .levelC_EndpointSecurity)
        XCTAssertTrue(full.canUseLevelC)
    }

    func testAnyMissingCheckMeansB() {
        let base = EndpointSecurityActivationState(
            extensionInstalled: true,
            userApproved: true,
            fullDiskAccessGranted: true,
            esClientStarted: true,
            esClientError: nil
        )

        var missingInstall = base; missingInstall.extensionInstalled = false
        XCTAssertEqual(missingInstall.activeLevel, .levelB_FSEvents)

        var missingApproval = base; missingApproval.userApproved = false
        XCTAssertEqual(missingApproval.activeLevel, .levelB_FSEvents)

        var missingFDA = base; missingFDA.fullDiskAccessGranted = false
        XCTAssertEqual(missingFDA.activeLevel, .levelB_FSEvents)

        var missingStarted = base; missingStarted.esClientStarted = false
        XCTAssertEqual(missingStarted.activeLevel, .levelB_FSEvents)

        var hasError = base; hasError.esClientError = "es_new_client failed"
        XCTAssertEqual(hasError.activeLevel, .levelB_FSEvents)
    }

    func testStatusLinesArePlainAndHonest() {
        let b = WatchLevelStatus()
        XCTAssertTrue(b.statusLine.contains("Level B (FSEvents)"))
        XCTAssertTrue(b.statusLine.contains("Writing app name is not recorded"))
        XCTAssertTrue(b.appNameLimitRowText.lowercased().contains("level b"))

        let c = WatchLevelStatus(activation: EndpointSecurityActivationState(extensionInstalled: true, userApproved: true, fullDiskAccessGranted: true, esClientStarted: true))
        XCTAssertTrue(c.statusLine.contains("Level C (Endpoint Security)"))
        XCTAssertTrue(c.appNameLimitRowText.contains("may not include an app name"))
    }
}
