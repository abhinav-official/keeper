import XCTest
@testable import Keeper

final class ChatSettingsStoreTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let suite = "ChatSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testDefaultsAreBYOKOffAndFMRoute() {
        let store = ChatSettingsStore(defaults: makeDefaults())
        let settings = store.load()
        XCTAssertEqual(settings, .default)
        XCTAssertEqual(settings.route, .foundationModels)
        XCTAssertFalse(settings.byokEnabled)
        XCTAssertFalse(settings.byokDisclosureAcknowledged)
        XCTAssertEqual(settings.byokEndpoint, "")
        XCTAssertEqual(settings.byokModel, "")
    }

    func testRoundTripPersistsNonSecretSettings() {
        let defaults = makeDefaults()
        let store = ChatSettingsStore(defaults: defaults)
        var settings = ChatSettings.default
        settings.route = .byok
        settings.byokEnabled = true
        settings.byokDisclosureAcknowledged = true
        settings.byokEndpoint = "https://example.com/v1/chat/completions"
        settings.byokModel = "gpt-4o-mini"

        store.save(settings)
        let loaded = store.load()

        XCTAssertEqual(loaded, settings)
    }

    func testDoesNotStoreAPIKey() {
        let defaults = makeDefaults()
        let store = ChatSettingsStore(defaults: defaults)
        var settings = ChatSettings.default
        settings.byokEndpoint = "https://example.com"
        store.save(settings)

        let data = defaults.data(forKey: "keeper.chat.settings")
        let string = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertFalse(string.contains("sk-"))
        XCTAssertFalse(string.contains("apiKey"))
        XCTAssertFalse(string.contains("api_key"))
    }
}
