import Foundation

enum AnswerRouteKind: String, Codable, Equatable, Sendable {
    case foundationModels
    case byok
}

struct ChatSettings: Equatable, Sendable {
    var route: AnswerRouteKind = .foundationModels
    var byokEnabled: Bool = false
    var byokDisclosureAcknowledged: Bool = false
    /// User-supplied BYOK endpoint. Empty means not configured.
    var byokEndpoint: String = ""
    /// User-supplied model name for BYOK provider.
    var byokModel: String = ""

    static let byokDisclosureText = "If you turn this on, the chunks used for an answer leave this Mac and go to the provider you choose."

    static let `default` = ChatSettings()
}

enum CitationKind: String, Codable, Equatable, Sendable {
    case file
    case gitCommit
    case systemSnapshot
}

struct RetrievedChunk: Equatable, Sendable {
    let kind: CitationKind
    let path: String
    let chunkIndex: Int
    let text: String
    let eventTime: Date?
    let score: Double
    let source: String
    // S8 git metadata (no diff text)
    let commitHash: String?
    let shortHash: String?
    let repoPath: String?
    let messageSubject: String?
    let filesSummary: String?

    init(kind: CitationKind = .file,
         path: String,
         chunkIndex: Int,
         text: String,
         eventTime: Date?,
         score: Double,
         source: String,
         commitHash: String? = nil,
         shortHash: String? = nil,
         repoPath: String? = nil,
         messageSubject: String? = nil,
         filesSummary: String? = nil) {
        self.kind = kind
        self.path = path
        self.chunkIndex = chunkIndex
        self.text = text
        self.eventTime = eventTime
        self.score = score
        self.source = source
        self.commitHash = commitHash
        self.shortHash = shortHash
        self.repoPath = repoPath
        self.messageSubject = messageSubject
        self.filesSummary = filesSummary
    }
}

struct Citation: Equatable, Sendable {
    let kind: CitationKind
    let path: String
    let eventDate: Date?
    let eventDateText: String
    let chunkIndex: Int
    let snippet: String
    // S8 git metadata
    let commitHash: String?
    let shortHash: String?
    let repoPath: String?
    let messageSubject: String?

    init(kind: CitationKind = .file,
         path: String,
         eventDate: Date?,
         eventDateText: String,
         chunkIndex: Int,
         snippet: String,
         commitHash: String? = nil,
         shortHash: String? = nil,
         repoPath: String? = nil,
         messageSubject: String? = nil) {
        self.kind = kind
        self.path = path
        self.eventDate = eventDate
        self.eventDateText = eventDateText
        self.chunkIndex = chunkIndex
        self.snippet = snippet
        self.commitHash = commitHash
        self.shortHash = shortHash
        self.repoPath = repoPath
        self.messageSubject = messageSubject
    }
}

struct ChatAnswer: Equatable, Sendable {
    let text: String
    let citations: [Citation]
    let route: AnswerRouteKind
}

enum ChatFailure: Error, Equatable, Sendable {
    case emptyQuestion
    case indexUnavailable
    case searchUnavailable(String)
    case noRecord
    case foundationModelsUnavailable
    case byokDisabled
    case byokMissingKey
    case byokDisclosureRequired
    case byokInvalidEndpoint
    case byokRequestFailed(String)
    case providerFailed(String)
    case invalidCitations
    case storeUnavailable(String)

    var plainMessage: String {
        switch self {
        case .emptyQuestion:
            return "Ask me about a file, a change, or a day."
        case .indexUnavailable:
            return "Keeper is still getting ready. Try again in a moment."
        case .searchUnavailable:
            return "I couldn't search your records just now. Try again in a moment."
        case .noRecord:
            return NoRecordAnswer.text
        case .foundationModelsUnavailable:
            return "Apple Intelligence is off or unavailable on this Mac, so I can't answer the usual way. You can turn on BYOK in Settings if you want to use your own provider."
        case .byokDisabled:
            return "BYOK is off. Turn it on in Settings if you want to use your own provider."
        case .byokMissingKey:
            return "Add an API key in Settings to use BYOK."
        case .byokDisclosureRequired:
            return "Before turning on BYOK, here’s what to know: \(ChatSettings.byokDisclosureText)"
        case .byokInvalidEndpoint:
            return "The BYOK address doesn’t look right. Check it in Settings."
        case .byokRequestFailed:
            return "I couldn't get an answer from your BYOK provider just now. Try again."
        case .providerFailed:
            return "I couldn't answer that just now. Please try again."
        case .invalidCitations:
            return "I found some records, but I couldn't make a clear answer from them. Try asking a bit more specifically."
        case .storeUnavailable:
            return "I couldn't read Keeper’s records just now. Try again in a moment."
        }
    }
}

enum ChatLimits {
    static let maxRetrievedChunks = 6
    static let maxChunkChars = 500
    static let maxTotalContextChars = 6_000
    static let maxQuestionChars = 500
    static let maxAnswerWords = 120
    static let retrievalTimeoutSeconds: TimeInterval = 2
    static let generationTimeoutSeconds: TimeInterval = 15
    static let byokTimeoutSeconds: TimeInterval = 20
}
