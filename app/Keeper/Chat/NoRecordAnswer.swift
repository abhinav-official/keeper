import Foundation

enum NoRecordAnswer {
    static let text = "I couldn't find a record for that on this Mac."
    static let detail = "Try a file name, a folder, or a day like yesterday."

    static func answer() -> ChatAnswer {
        ChatAnswer(text: text, citations: [], route: .foundationModels)
    }
}
