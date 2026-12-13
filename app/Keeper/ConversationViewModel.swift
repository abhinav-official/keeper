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

protocol ConversationPersisting: AnyObject {
    func createConversation(_ summary: ConversationSummary) throws
    func fetchConversationSummaries(limit: Int) throws -> [ConversationSummary]
    func fetchConversationMessages(conversationID: String, limit: Int) throws -> [ConversationMessageRecord]
    func appendConversationMessages(conversationID: String, title: String, createdAt: Date, messages: [ConversationMessageRecord]) throws
    func deleteConversation(conversationID: String) throws
    func deleteConversationMessage(messageID: String) throws
}

extension SQLiteStore: ConversationPersisting {}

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
    @Published private(set) var snapshotSummaryLine: String = "No system snapshot yet."
    @Published private(set) var snapshotDetailLine: String = "Snapshots run every 5 minutes while Keeper is active."
    @Published var focusQuestionTrigger: Int = 0

    // S12 history
    @Published private(set) var conversationSummaries: [ConversationSummary] = []
    @Published private(set) var activeConversationID: String?
    @Published private(set) var activeConversationTitle: String = "New conversation"

    private var chatServiceProvider: () -> any ChatAnswering
    private let citationOpener: any CitationOpening
    private var activeTask: Task<Void, Never>?
    private(set) var lastQuestion: String?
    private weak var conversationStore: (any ConversationPersisting)?
    private var nextMessageSeq: Int = 0
    private var activeConversationCreatedAt: Date = Date()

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

    func attachConversationStore(_ store: any ConversationPersisting) {
        let wasNil = self.conversationStore == nil
        self.conversationStore = store
        reloadConversationSummaries()
        if activeConversationID == nil {
            if let first = conversationSummaries.first {
                selectConversation(id: first.id)
            } else {
                createNewConversation()
            }
        } else if wasNil {
            // Keep current in-memory conversation; it will be persisted on next turn.
            // If DB already has conversations, prefer showing them in sidebar.
            if !conversationSummaries.contains(where: { $0.id == activeConversationID }) {
                // Keep active in-memory conversation as-is; user can create/save by sending.
            }
        }
    }

    func reloadConversationSummaries() {
        guard let conversationStore else { return }
        conversationSummaries = (try? conversationStore.fetchConversationSummaries(limit: 200)) ?? []
    }

    func createNewConversation() {
        let now = Date()
        let summary = ConversationSummary(id: UUID().uuidString, title: "New conversation", createdAt: now, updatedAt: now, lastMessageAt: now)
        if let conversationStore {
            try? conversationStore.createConversation(summary)
        }
        activeConversationID = summary.id
        activeConversationTitle = summary.title
        activeConversationCreatedAt = summary.createdAt
        messages = []
        lastKeeperMessageKind = nil
        lastFailure = nil
        inlineNotice = nil
        lastQuestion = nil
        nextMessageSeq = 0
        reloadConversationSummaries()
        onStateChanged?()
    }

    func selectConversation(id: String) {
        guard let conversationStore else {
            activeConversationID = id
            return
        }
        guard let summary = (try? conversationStore.fetchConversationSummaries(limit: 500))?.first(where: { $0.id == id }) ?? conversationSummaries.first(where: { $0.id == id }) else {
            return
        }
        let records = (try? conversationStore.fetchConversationMessages(conversationID: id, limit: 1000)) ?? []
        activeConversationID = summary.id
        activeConversationTitle = summary.title
        activeConversationCreatedAt = summary.createdAt
        messages = records.map { record in
            let displayText: String
            if record.role == .keeper && record.kind == .normal {
                let cleaned = AnswerCitationValidator.cleanedDisplayText(from: record.text)
                displayText = cleaned.isEmpty ? record.text : cleaned
            } else {
                displayText = record.text
            }
            return ConversationMessage(
                id: UUID(uuidString: record.id) ?? UUID(),
                role: record.role,
                text: displayText,
                citations: record.citations.map { $0.toCitation() },
                kind: record.kind
            )
        }
        nextMessageSeq = (records.map(\.seq).max() ?? -1) + 1
        lastKeeperMessageKind = messages.last(where: { $0.role == .keeper })?.kind
        lastFailure = nil
        inlineNotice = nil
        lastQuestion = messages.last(where: { $0.role == .user })?.text
        onStateChanged?()
    }

    func deleteConversation(id: String) {
        guard let conversationStore else { return }
        try? conversationStore.deleteConversation(conversationID: id)
        reloadConversationSummaries()
        if activeConversationID == id {
            if let next = conversationSummaries.first {
                selectConversation(id: next.id)
            } else {
                createNewConversation()
            }
        }
    }

    private func ensureActiveConversationForSubmit() {
        if activeConversationID == nil {
            if let conversationStore {
                attachConversationStore(conversationStore)
            } else {
                let now = Date()
                activeConversationID = UUID().uuidString
                activeConversationTitle = "New conversation"
                activeConversationCreatedAt = now
                nextMessageSeq = 0
            }
        }
        guard activeConversationID != nil else { return }
        if activeConversationTitle == "New conversation", let first = (messages.first(where: { $0.role == .user })?.text ?? lastQuestion) {
            activeConversationTitle = Self.makeConversationTitle(from: first)
        }
    }

    private static func makeConversationTitle(from question: String) -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "New conversation" }
        let maxLen = 60
        if trimmed.count <= maxLen { return trimmed }
        let idx = trimmed.index(trimmed.startIndex, offsetBy: maxLen)
        return String(trimmed[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private func persist(messages newMessages: [ConversationMessage]) {
        guard let conversationStore, let conversationID = activeConversationID else { return }
        guard !newMessages.isEmpty else { return }
        let baseSeq = nextMessageSeq
        let now = Date()
        var records: [ConversationMessageRecord] = []
        for (offset, message) in newMessages.enumerated() {
            let messageID = message.id.uuidString
            let seq = baseSeq + offset
            let citationRecords = message.citations.enumerated().map { index, citation in
                CitationRecord.from(citation: citation, messageID: messageID, ordinal: index)
            }
            records.append(ConversationMessageRecord(
                id: messageID,
                conversationID: conversationID,
                role: message.role,
                kind: message.kind,
                text: message.text,
                createdAt: now,
                seq: seq,
                citations: citationRecords
            ))
        }
        nextMessageSeq = baseSeq + newMessages.count
        if activeConversationTitle == "New conversation", let firstUser = (newMessages.first(where: { $0.role == .user }) ?? messages.first(where: { $0.role == .user }))?.text {
            activeConversationTitle = Self.makeConversationTitle(from: firstUser)
        }
        try? conversationStore.appendConversationMessages(conversationID: conversationID, title: activeConversationTitle, createdAt: activeConversationCreatedAt, messages: records)
        reloadConversationSummaries()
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

        ensureActiveConversationForSubmit()
        let userMessage = ConversationMessage(role: .user, text: question)
        messages.append(userMessage)
        persist(messages: [userMessage])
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
        // S16: retry re-runs the same turn in place (no new user message, no duplicate card).
        if let last = messages.last, last.role == .keeper, last.kind == .failure {
            messages.removeLast()
            if let store = conversationStore {
                try? store.deleteConversationMessage(messageID: last.id.uuidString)
            }
            // Keep nextMessageSeq monotonic; do not reuse deleted seq.
        }
        lastKeeperMessageKind = nil
        lastFailure = nil
        inlineNotice = nil
        isAnswering = true
        onAnsweringStateChanged?(true)
        onStateChanged?()

        let service = chatServiceProvider()
        let question = lastQuestion
        activeTask = Task { [weak self] in
            let result = await service.answer(question: question)
            await MainActor.run {
                guard let self else { return }
                self.handle(result: result)
            }
        }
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

    func setSystemSnapshot(latest: SystemSnapshotRecord?, isPaused: Bool, lastSaveFailed: Bool) {
        if isPaused {
            if let latest {
                snapshotSummaryLine = Self.snapshotSummary(for: latest)
                snapshotDetailLine = "Snapshots paused while Keeper is paused."
            } else {
                snapshotSummaryLine = "No system snapshot yet."
                snapshotDetailLine = "Snapshots paused while Keeper is paused."
            }
            onStateChanged?()
            return
        }

        if lastSaveFailed {
            if let latest {
                snapshotSummaryLine = Self.snapshotSummary(for: latest)
            } else {
                snapshotSummaryLine = "No system snapshot yet."
            }
            snapshotDetailLine = "Keeper couldn't save the latest system snapshot. Try again later."
            onStateChanged?()
            return
        }

        guard let latest else {
            snapshotSummaryLine = "No system snapshot yet."
            snapshotDetailLine = "Snapshots run every 5 minutes while Keeper is active."
            onStateChanged?()
            return
        }

        snapshotSummaryLine = Self.snapshotSummary(for: latest)
        snapshotDetailLine = Self.snapshotTopAppsLine(for: latest)
        onStateChanged?()
    }

    static func snapshotSummary(for record: SystemSnapshotRecord) -> String {
        let time = snapshotTimeFormatter.string(from: record.capturedDate)
        let ramUsed = formatBytes(record.ramUsedBytes)
        let ramTotal = formatBytes(record.ramTotalBytes)
        let cpu = String(format: "%.0f%%", record.cpuPercent)
        let diskFree = formatBytes(record.diskAvailableBytes)
        return "Last snapshot: \(time) — RAM \(ramUsed) / \(ramTotal), CPU \(cpu), Disk \(diskFree) free."
    }

    static func snapshotTopAppsLine(for record: SystemSnapshotRecord) -> String {
        guard record.topAppsStatus != .unavailable, !record.topApps.isEmpty else {
            return "Top apps by memory unavailable for this snapshot."
        }
        let names = record.topApps.prefix(5).map { app in
            "\(app.appName) \(formatBytes(app.measureValueBytes))"
        }
        let prefix = record.topAppsStatus == .partial ? "Top apps by memory (partial): " : "Top apps by memory: "
        return prefix + names.joined(separator: ", ")
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .memory
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }

    private static let snapshotTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "HH:mm"
        return f
    }()

    func openCitation(_ citation: Citation) {
        if citation.kind == .systemSnapshot {
            let detail = citation.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            inlineNotice = detail.isEmpty ? "System snapshot: \(citation.eventDateText)" : "System snapshot (\(citation.eventDateText)): \(detail)"
            return
        }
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
        let msg: ConversationMessage
        switch result {
        case .success(let answer):
            msg = ConversationMessage(role: .keeper, text: answer.text, citations: answer.citations, kind: .normal)
            lastKeeperMessageKind = .normal
            lastFailure = nil
        case .failure(let failure):
            msg = message(for: failure)
            lastKeeperMessageKind = msg.kind
            lastFailure = failure
        }
        messages.append(msg)
        persist(messages: [msg])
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
