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

enum KeeperPauseBanner: Equatable {
    case noFullDiskAccess
    case paused
    case noPickedFolders

    var line: String {
        switch self {
        case .noFullDiskAccess:
            return "Keeper is paused because Full Disk Access is not granted."
        case .paused:
            return "Keeper is paused."
        case .noPickedFolders:
            return "No folders are picked for Keeper to watch."
        }
    }

    var actionTitle: String {
        switch self {
        case .noFullDiskAccess:
            return "Open System Settings"
        case .paused:
            return "Open What Keeper cannot see"
        case .noPickedFolders:
            return "Open What Keeper cannot see"
        }
    }
}

enum KeeperPanelAction: Equatable {
    case focusQuestion
    case openSettings
    case tryAgain
    case openSystemSettings
    case openSightLimits
}

@MainActor
final class ConversationViewModel: ObservableObject {
    @Published var draft: String = ""
    @Published private(set) var messages: [ConversationMessage] = []
    @Published private(set) var isAnswering: Bool = false
    @Published private(set) var inlineNotice: String? = nil
    @Published private(set) var lastKeeperMessageKind: ConversationMessage.Kind?
    @Published private(set) var lastFailure: ChatFailure?
    @Published private(set) var pauseBanner: KeeperPauseBanner?
    @Published private(set) var isIndexing: Bool = false
    @Published var focusQuestionTrigger: Int = 0

    private var chatServiceProvider: () -> any ChatAnswering
    private let citationOpener: any CitationOpening
    private var activeTask: Task<Void, Never>?
    private(set) var lastQuestion: String?

    var onAnsweringStateChanged: ((Bool) -> Void)?
    var onStateChanged: (() -> Void)?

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
        lastQuestion = question
        draft = ""
        isAnswering = true
        onAnsweringStateChanged?(true)
        onStateChanged?()

        let service = chatServiceProvider()
        activeTask = Task { [weak self] in
            let result = await service.answer(question: question)
            await MainActor.run {
                guard let self else { return }
                self.handle(result: result)
            }
        }
    }

    func retryLastQuestion() {
        guard !isAnswering, let lastQuestion else { return }
        draft = lastQuestion
        submitDraft()
    }

    func requestFocusQuestion() {
        focusQuestionTrigger += 1
    }

    func setPauseBanner(_ banner: KeeperPauseBanner?) {
        pauseBanner = banner
        onStateChanged?()
    }

    func setIndexing(_ indexing: Bool) {
        guard isIndexing != indexing else { return }
        isIndexing = indexing
        onStateChanged?()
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
            let msg = ConversationMessage(role: .keeper, text: answer.text, citations: answer.citations, kind: .normal)
            messages.append(msg)
            lastKeeperMessageKind = .normal
            lastFailure = nil
        case .failure(let failure):
            let msg = message(for: failure)
            messages.append(msg)
            lastKeeperMessageKind = msg.kind
            lastFailure = failure
        }
        isAnswering = false
        onAnsweringStateChanged?(false)
        onStateChanged?()
        activeTask = nil
    }

    func actionForLastResult() -> KeeperPanelAction? {
        guard let kind = lastKeeperMessageKind else { return nil }
        switch kind {
        case .normal:
            return nil
        case .noRecord:
            return .focusQuestion
        case .unavailable:
            // FM unavailable / BYOK config issues -> settings is the clear action.
            switch lastFailure {
            case .foundationModelsUnavailable, .byokDisabled, .byokMissingKey, .byokDisclosureRequired, .byokInvalidEndpoint:
                return .openSettings
            default:
                return .openSettings
            }
        case .failure:
            switch lastFailure {
            case .indexUnavailable, .searchUnavailable, .storeUnavailable, .byokRequestFailed, .providerFailed, .invalidCitations, .emptyQuestion:
                return .tryAgain
            case .none:
                return .tryAgain
            default:
                return .tryAgain
            }
        }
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
