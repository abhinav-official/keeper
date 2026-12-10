import Foundation

struct BYOKConfig: Equatable, Sendable {
    let endpoint: String
    let model: String
}

final class BYOKAnswerProvider: AnswerProvider, @unchecked Sendable {
    let route: AnswerRouteKind = .byok
    private let keyStore: any BYOKKeyStore
    private let settingsProvider: () -> ChatSettings
    private let session: URLSession

    init(keyStore: any BYOKKeyStore,
         settingsProvider: @escaping () -> ChatSettings,
         session: URLSession = .shared) {
        self.keyStore = keyStore
        self.settingsProvider = settingsProvider
        self.session = session
    }

    func isAvailable() -> Bool {
        let settings = settingsProvider()
        guard settings.byokEnabled, settings.byokDisclosureAcknowledged else { return false }
        guard let key = try? keyStore.loadKey(), !key.isEmpty else { return false }
        guard let url = URL(string: settings.byokEndpoint), url.scheme == "https" else { return false }
        return true
    }

    func generate(system: String, user: String) async throws -> String {
        let settings = settingsProvider()
        guard settings.byokEnabled else { throw ChatFailure.byokDisabled }
        guard settings.byokDisclosureAcknowledged else { throw ChatFailure.byokDisclosureRequired }
        guard let endpointURL = URL(string: settings.byokEndpoint),
              endpointURL.scheme == "https" else {
            throw ChatFailure.byokInvalidEndpoint
        }
        let key: String
        do {
            guard let loaded = try keyStore.loadKey(), !loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ChatFailure.byokMissingKey
            }
            key = loaded
        } catch let e as ChatFailure {
            throw e
        } catch {
            throw ChatFailure.byokMissingKey
        }

        let model = settings.byokModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "model": model.isEmpty ? "gpt-4o-mini" : model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": 0.2,
            "max_tokens": 300
        ]

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = ChatLimits.byokTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Do not include key/headers in error.
            throw ChatFailure.byokRequestFailed("network")
        }

        guard let http = response as? HTTPURLResponse else {
            throw ChatFailure.byokRequestFailed("invalid response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatFailure.byokRequestFailed("status \(http.statusCode)")
        }

        return try Self.parseAnswerText(from: data)
    }

    static func parseAnswerText(from data: Data) throws -> String {
        let obj = try JSONSerialization.jsonObject(with: data, options: [])
        guard let dict = obj as? [String: Any],
              let choices = dict["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw ChatFailure.byokRequestFailed("parse")
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ChatFailure.byokRequestFailed("empty") }
        return trimmed
    }
}
