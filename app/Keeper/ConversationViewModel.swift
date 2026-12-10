import Foundation

struct ConversationMessage: Identifiable, Equatable {
    enum Role: String, Equatable {
        case user
    }

    let id: UUID
    let role: Role
    let text: String

    init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

final class ConversationViewModel: ObservableObject {
    @Published var draft: String = ""
    @Published private(set) var messages: [ConversationMessage] = []

    func submitDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        messages.append(ConversationMessage(role: .user, text: trimmed))
        draft = ""
    }
}
