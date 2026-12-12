import Foundation

struct ConversationMessage: Identifiable, Equatable {
    enum Role: String, Equatable {
        case user
        case keeper
    }

    enum Kind: Equatable {
        case normal
        case noRecord
        case failure
        case unavailable
    }

    let id: UUID
    let role: Role
    let text: String
    let citations: [Citation]
    let kind: Kind

    init(id: UUID = UUID(), role: Role, text: String, citations: [Citation] = [], kind: Kind = .normal) {
        self.id = id
        self.role = role
        self.text = text
        self.citations = citations
        self.kind = kind
    }
}

@MainActor
final class ConversationViewModel: ObservableObject {
    @Published var draft: String = ""
    @Published private(set) var messages: [ConversationMessage] = []
    @Published private(set) var isAnswering: Bool = false
    @Published private(set) var inlineNotice: String? = nil

    private var chatServiceProvider: () -> any ChatAnswering
    private let citationOpener: any CitationOpening
    private var activeTask: Task<Void, Never>?

    var onAnsweringStateChanged: ((Bool) -> Void)?

    init(chatService: any ChatAnswering = NoopChatService(), citationOpener: any CitationOpening = WorkspaceCitationOpener()) {
        self.chatServiceProvider = { chatService }
        self.citationOpener = citationOpener
    }

    init(chatServiceProvider: @escaping () -> any ChatAnswering, citationOpener: any CitationOpening = WorkspaceCitationOpener()) {
        self.chatServiceProvider = chatServiceProvider
        self.citationOpener = citationOpener
    }

    func setChatService(_ service: any ChatAnswering) {
        self.chatServiceProvider = { service }
    }

    func submitDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !isAnswering else { return }

        var question = trimmed
        if question.count > ChatLimits.maxQuestionChars {
            question = String(question.prefix(ChatLimits.maxQuestionChars))
            inlineNotice = "Question shortened to fit Keeper's limit."
        } else {
            inlineNotice = nil
        }

        let userMessage = ConversationMessage(role: .user, text: question)
        messages.append(userMessage)
        draft = ""
        isAnswering = true
        onAnsweringStateChanged?(true)

        let service = chatServiceProvider()
        activeTask = Task { [weak self] in
            let result = await service.answer(question: question)
            await MainActor.run {
                guard let self else { return }
                self.handle(result: result)
            }
        }
    }

    func openCitation(_ citation: Citation) {
        let ok = citationOpener.openCitation(citation)
        let missing = CitationOpenMessages.missing(for: citation.kind)
        if ok {
            if inlineNotice == missing || inlineNotice == CitationOpenMessages.missingFile || inlineNotice == CitationOpenMessages.missingRepoFolder {
                inlineNotice = nil
            }
        } else {
            inlineNotice = missing
        }
    }

    private func handle(result: Result<ChatAnswer, ChatFailure>) {
        switch result {
        case .success(let answer):
            messages.append(ConversationMessage(role: .keeper, text: answer.text, citations: answer.citations, kind: .normal))
        case .failure(let failure):
            messages.append(message(for: failure))
        }
        isAnswering = false
        onAnsweringStateChanged?(false)
        activeTask = nil
    }

    private func message(for failure: ChatFailure) -> ConversationMessage {
        switch failure {
        case .noRecord:
            let text = [NoRecordAnswer.text, NoRecordAnswer.detail].joined(separator: " ")
            return ConversationMessage(role: .keeper, text: text, citations: [], kind: .noRecord)
        case .foundationModelsUnavailable, .byokDisabled, .byokMissingKey, .byokDisclosureRequired, .byokInvalidEndpoint:
            return ConversationMessage(role: .keeper, text: failure.plainMessage, citations: [], kind: .unavailable)
        case .indexUnavailable, .searchUnavailable, .storeUnavailable, .byokRequestFailed, .providerFailed, .invalidCitations, .emptyQuestion:
            return ConversationMessage(role: .keeper, text: failure.plainMessage, citations: [], kind: .failure)
        }
    }
}

struct NoopChatService: ChatAnswering {
    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        .failure(.indexUnavailable)
    }
}
