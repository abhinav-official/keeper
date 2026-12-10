import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

final class FoundationModelsAnswerProvider: AnswerProvider, @unchecked Sendable {
    let route: AnswerRouteKind = .foundationModels

    func isAvailable() -> Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        return false
        #else
        return false
        #endif
    }

    func generate(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else {
                throw ChatFailure.foundationModelsUnavailable
            }
            let session = LanguageModelSession(instructions: system)
            do {
                let response = try await session.respond(to: user)
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { throw ChatFailure.providerFailed("empty response") }
                return text
            } catch let e as ChatFailure {
                throw e
            } catch {
                throw ChatFailure.providerFailed(String(describing: error))
            }
        }
        throw ChatFailure.foundationModelsUnavailable
        #else
        throw ChatFailure.foundationModelsUnavailable
        #endif
    }
}
