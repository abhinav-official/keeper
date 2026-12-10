import XCTest
@testable import Keeper

final class FoundationModelsAnswerProviderTests: XCTestCase {
    func testRouteIsFoundationModels() {
        let provider = FoundationModelsAnswerProvider()
        XCTAssertEqual(provider.route, .foundationModels)
    }

    func testGenerateThrowsUnavailableWhenNotAvailable() async {
        let provider = FoundationModelsAnswerProvider()
        // If unavailable on this Mac, generate must throw foundationModelsUnavailable.
        // If available, we do not call generate (no real model answer in tests).
        if !provider.isAvailable() {
            do {
                _ = try await provider.generate(system: "sys", user: "hi")
                XCTFail("Expected foundationModelsUnavailable")
            } catch let e as ChatFailure {
                XCTAssertEqual(e, .foundationModelsUnavailable)
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        } else {
            XCTAssertTrue(provider.isAvailable())
        }
    }

    func testUnavailableFailureMessageIsPlainAndOffersBYOK() {
        let msg = ChatFailure.foundationModelsUnavailable.plainMessage
        XCTAssertTrue(msg.contains("Apple Intelligence is off or unavailable"))
        XCTAssertTrue(msg.contains("BYOK"))
    }
}
