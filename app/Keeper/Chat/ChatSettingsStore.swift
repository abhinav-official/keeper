import Foundation

final class ChatSettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "keeper.chat.settings") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> ChatSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(PersistedChatSettings.self, from: data) else {
            return .default
        }
        return decoded.chatSettings
    }

    func save(_ settings: ChatSettings) {
        let persisted = PersistedChatSettings(settings: settings)
        guard let data = try? JSONEncoder().encode(persisted) else { return }
        defaults.set(data, forKey: key)
    }

    private struct PersistedChatSettings: Codable {
        var route: AnswerRouteKind
        var byokEnabled: Bool
        var byokDisclosureAcknowledged: Bool
        var byokEndpoint: String
        var byokModel: String

        init(settings: ChatSettings) {
            route = settings.route
            byokEnabled = settings.byokEnabled
            byokDisclosureAcknowledged = settings.byokDisclosureAcknowledged
            byokEndpoint = settings.byokEndpoint
            byokModel = settings.byokModel
        }

        var chatSettings: ChatSettings {
            ChatSettings(
                route: route,
                byokEnabled: byokEnabled,
                byokDisclosureAcknowledged: byokDisclosureAcknowledged,
                byokEndpoint: byokEndpoint,
                byokModel: byokModel
            )
        }
    }
}
