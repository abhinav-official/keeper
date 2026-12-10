import Foundation

enum NoRecordAnswer {
    static let text = "I couldn't find a record for that on this Mac."
    static let detail = "Keeper only answers from files it has indexed and is allowed to see."

    static func answer() -> ChatAnswer {
        ChatAnswer(text: text, citations: [], route: .foundationModels)
    }
}
