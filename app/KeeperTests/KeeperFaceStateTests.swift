import XCTest
@testable import Keeper

final class KeeperFaceStateTests: XCTestCase {

    func testPrecedencePausedBeatsAnsweringIndexingError() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: true,
            isAccessMissing: true,
            isAnswering: true,
            isIndexing: true,
            lastResultKind: .failure
        ))
        XCTAssertEqual(state, .pausedNoGrant)
    }

    func testPrecedenceBlockedFirstRunBeatsEverything() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: false,
            isPaused: true,
            isAccessMissing: true,
            isAnswering: true,
            isIndexing: true,
            lastResultKind: .failure
        ))
        XCTAssertEqual(state, .firstRun)
    }

    func testPrecedenceErrorBadgeBeatsIdleAndNoResultButNotBlocked() {
        let error = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: false,
            isIndexing: false,
            lastResultKind: .failure
        ))
        XCTAssertEqual(error, .error)

        let unavailable = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: false,
            isIndexing: false,
            lastResultKind: .unavailable
        ))
        XCTAssertEqual(unavailable, .error)

        let blocked = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: true,
            isAccessMissing: true,
            isAnswering: false,
            isIndexing: false,
            lastResultKind: .failure
        ))
        XCTAssertEqual(blocked, .pausedNoGrant)
    }

    func testPrecedenceAnsweringBeatsIndexing() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: true,
            isIndexing: true,
            lastResultKind: .normal
        ))
        XCTAssertEqual(state, .answering)
    }

    func testPrecedenceIndexingBeatsIdle() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: false,
            isIndexing: true,
            lastResultKind: nil
        ))
        XCTAssertEqual(state, .indexing)
    }

    func testNoResultMapsToNoResultNotError() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: false,
            isIndexing: false,
            lastResultKind: .noRecord
        ))
        XCTAssertEqual(state, .noResult)
        XCTAssertFalse(state.showsErrorBadge)
        XCTAssertFalse(state.isMotionEligible)
    }

    func testIdleWhenNoSignals() {
        let state = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: true,
            isPaused: false,
            isAnswering: false,
            isIndexing: false,
            lastResultKind: nil
        ))
        XCTAssertEqual(state, .idle)
    }

    func testReduceMotionOnSelectsStillWorkingVariant() {
        let answering = OwlFace.menuBarImage(for: .answering, reduceMotion: true, frame: 0)
        let answeringFrame2 = OwlFace.menuBarImage(for: .answering, reduceMotion: true, frame: 1)
        XCTAssertEqual(answering.tiffRepresentation, answeringFrame2.tiffRepresentation)

        let indexing = OwlFace.menuBarImage(for: .indexing, reduceMotion: true, frame: 0)
        let indexingFrame2 = OwlFace.menuBarImage(for: .indexing, reduceMotion: true, frame: 1)
        XCTAssertEqual(indexing.tiffRepresentation, indexingFrame2.tiffRepresentation)
        // Still working form is template-rendered (not dimmed paused form).
        XCTAssertTrue(answering.isTemplate)
        XCTAssertTrue(indexing.isTemplate)
    }

    func testReduceMotionOffAllowsAnimatedFrames() {
        let f0 = OwlFace.menuBarImage(for: .answering, reduceMotion: false, frame: 0)
        let f1 = OwlFace.menuBarImage(for: .answering, reduceMotion: false, frame: 1)
        XCTAssertNotEqual(f0.tiffRepresentation, f1.tiffRepresentation)
    }

    func testErrorStateImageHasBadgeAndIsNotTemplate() {
        let image = OwlFace.menuBarImage(for: .error, reduceMotion: false, frame: 0)
        XCTAssertFalse(image.isTemplate)
    }

    func testPausedStateImageIsDimmedAndNotTemplate() {
        let image = OwlFace.menuBarImage(for: .pausedNoGrant, reduceMotion: false, frame: 0)
        XCTAssertFalse(image.isTemplate)
        XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
    }
}
