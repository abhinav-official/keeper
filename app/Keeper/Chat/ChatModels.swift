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
            return "Ask a question about your files."
        case .indexUnavailable:
            return "Keeper's index isn't ready yet."
        case .searchUnavailable:
            return "Keeper can't search its index right now."
        case .noRecord:
            return NoRecordAnswer.text
        case .foundationModelsUnavailable:
            return "Apple Intelligence is off or unavailable on this Mac. Keeper can't answer on the default route. You can turn on a BYOK route in settings if you want to use your own provider."
        case .byokDisabled:
            return "The BYOK route is off. Turn it on in settings if you want to use it."
        case .byokMissingKey:
            return "Add an API key to use the BYOK route."
        case .byokDisclosureRequired:
            return "Before turning on BYOK, Keeper needs to show you this: \(ChatSettings.byokDisclosureText)"
        case .byokInvalidEndpoint:
            return "The BYOK endpoint address is missing or not valid."
        case .byokRequestFailed:
            return "Keeper couldn't get an answer from the BYOK provider."
        case .providerFailed:
            return "Keeper couldn't answer right now."
        case .invalidCitations:
            return "Keeper couldn't answer from your Mac's records."
        case .storeUnavailable:
            return "Keeper couldn't read its records right now."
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
