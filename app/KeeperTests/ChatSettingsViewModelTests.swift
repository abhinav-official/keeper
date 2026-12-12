import XCTest
@testable import Keeper

@MainActor
final class ChatSettingsViewModelTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let suite = "ChatSettingsViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testDefaultStateIsBYOKOff() {
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: InMemoryBYOKKeyStore())
        XCTAssertEqual(model.settings.route, .foundationModels)
        XCTAssertFalse(model.settings.byokEnabled)
        XCTAssertFalse(model.settings.byokDisclosureAcknowledged)
        XCTAssertFalse(model.keySaved)
    }

    func testCannotEnableBYOKWithoutDisclosure() {
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: InMemoryBYOKKeyStore())
        model.setBYOKEnabled(true)
        XCTAssertFalse(model.settings.byokEnabled)
        XCTAssertEqual(model.statusMessage, "Read the disclosure before turning BYOK on.")
    }

    func testDisclosureAcknowledgmentRequiredBeforeEnable() {
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: InMemoryBYOKKeyStore())
        model.setDisclosureAcknowledged(true)
        model.setBYOKEnabled(true)
        XCTAssertTrue(model.settings.byokEnabled)
        XCTAssertTrue(model.settings.byokDisclosureAcknowledged)
    }

    func testCannotSelectBYOKRouteWithoutReadyConfig() {
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: InMemoryBYOKKeyStore())
        model.setRoute(.byok)
        XCTAssertEqual(model.settings.route, .foundationModels)
        XCTAssertNotNil(model.statusMessage)
    }

    func testCanSelectBYOKRouteWhenReady() {
        let keyStore = InMemoryBYOKKeyStore()
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: keyStore)
        model.setDisclosureAcknowledged(true)
        model.setBYOKEnabled(true)
        model.updateEndpoint("https://example.com/v1/chat/completions")
        model.updateModel("gpt-4o-mini")
        model.apiKeyDraft = "sk-test"
        model.saveKey()

        model.setRoute(.byok)

        XCTAssertEqual(model.settings.route, .byok)
        XCTAssertTrue(model.canUseBYOKRoute)
    }

    func testInvalidEndpointBlocksBYOKRoute() {
        let keyStore = InMemoryBYOKKeyStore()
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: makeDefaults()), keyStore: keyStore)
        model.setDisclosureAcknowledged(true)
        model.setBYOKEnabled(true)
        model.updateEndpoint("http://example.com")
        model.apiKeyDraft = "sk-test"
        model.saveKey()

        model.setRoute(.byok)

        XCTAssertEqual(model.settings.route, .foundationModels)
        XCTAssertFalse(model.hasValidEndpoint)
    }

    func testSaveAndRemoveKeyUsesKeyStoreOnly() throws {
        let keyStore = InMemoryBYOKKeyStore()
        let defaults = makeDefaults()
        let model = ChatSettingsViewModel(store: ChatSettingsStore(defaults: defaults), keyStore: keyStore)

        model.apiKeyDraft = "sk-secret"
        model.saveKey()
        XCTAssertTrue(model.keySaved)
        XCTAssertEqual(try keyStore.loadKey(), "sk-secret")
        XCTAssertEqual(model.apiKeyDraft, "") // never keep draft after save

        // Key not in UserDefaults
        let data = defaults.data(forKey: "keeper.chat.settings")
        let string = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertFalse(string.contains("sk-secret"))

        model.removeKey()
        XCTAssertFalse(model.keySaved)
        XCTAssertNil(try keyStore.loadKey())
    }

    func testDisclosureTextMatchesS6() {
        XCTAssertEqual(ChatSettings.byokDisclosureText, "If you turn this on, the chunks used for an answer leave this Mac and go to the provider you choose.")
    }
}
