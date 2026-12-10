import Foundation

protocol AnswerProvider: Sendable {
    var route: AnswerRouteKind { get }
    func isAvailable() -> Bool
    func generate(system: String, user: String) async throws -> String
}
