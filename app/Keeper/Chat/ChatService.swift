import Foundation

protocol ChatAnswering: Sendable {
    func answer(question: String) async -> Result<ChatAnswer, ChatFailure>
}

struct DaySummaryEvidence: Equatable, Sendable {
    let fileChanges: [DayFileChange]
    let commits: [GitCommitEvidence]
    let snapshots: [SystemSnapshotRecord]

    var isEmpty: Bool { fileChanges.isEmpty && commits.isEmpty && snapshots.isEmpty }
}

struct DayFileChange: Equatable, Sendable {
    let path: String
    let eventTime: Date?
    let summary: String
}

protocol DaySummaryProviding: Sendable {
    func daySummaryEvidence(for day: Date, policy: WatchPolicy) throws -> DaySummaryEvidence
}

enum CommonQuestion: Equatable, Sendable {
    case identity
    case capabilities
    case privacy
    case usage
}

enum ChatIntent: Equatable, Sendable {
    case greeting
    case common(CommonQuestion)
    case daySummary(Date)
    case fileOrGeneral
}

struct ChatIntentRouter: Sendable {
    static func detect(_ question: String, now: Date = Date(), calendar: Calendar = .current) -> ChatIntent {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let compact = lower.replacingOccurrences(of: "[^a-z0-9\\s]", with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if compact.isEmpty { return .fileOrGeneral }

        let greetings: Set<String> = [
            "hi", "hello", "hey", "yo", "hiya", "howdy",
            "good morning", "good afternoon", "good evening",
            "thanks", "thank you", "ok", "okay", "cool", "great"
        ]
        if greetings.contains(compact) {
            return .greeting
        }
        // Short greeting-like messages ("hi keeper", "hello there")
        let greetingPrefixes = ["hi ", "hello ", "hey ", "yo ", "good morning", "good afternoon", "good evening"]
        if compact.count <= 24 && greetingPrefixes.contains(where: { compact.hasPrefix($0) }) {
            return .greeting
        }

        // Common questions about Keeper itself. These are not file
        // questions, so they must never fall into retrieval and come
        // back as a false no-record or a garbled README answer.
        let identity: Set<String> = [
            "who are you", "who are u", "what are you", "what is keeper",
            "whats keeper", "tell me about yourself", "your name",
            "whats your name", "what is your name", "are you ai",
            "are you an ai", "who made you", "who created you",
            "who built you", "introduce yourself"
        ]
        if identity.contains(compact) { return .common(.identity) }

        let capabilities: Set<String> = [
            "what can you do", "what do you do", "help",
            "what can i ask", "what can i ask you", "your features",
            "features", "capabilities", "what are your features",
            "what are you for", "why do you exist"
        ]
        if capabilities.contains(compact) { return .common(.capabilities) }

        let privacy: Set<String> = [
            "is my data private", "where is my data stored",
            "where do you store my data", "do you send my data",
            "is this local", "are you local", "privacy",
            "is my data safe", "do you upload my files"
        ]
        if privacy.contains(compact) { return .common(.privacy) }

        let usage: Set<String> = [
            "how do i use you", "how does this work", "how do you work",
            "give me examples", "examples", "example questions",
            "how to use keeper", "how do i use keeper"
        ]
        if usage.contains(compact) { return .common(.usage) }

        let dayKeywords = ["day", "today", "yesterday", "this morning", "tonight", "full day", "my day"]
        let asksAboutDay = dayKeywords.contains(where: { lower.contains($0) }) &&
            ["how", "what", "summary", "summarize", "went", "did i do", "happened", "recap", "gist", "tell me"].contains(where: { lower.contains($0) })
        if asksAboutDay {
            let target = Self.targetDay(from: lower, now: now, calendar: calendar)
            return .daySummary(target)
        }

        return .fileOrGeneral
    }

    static func targetDay(from lower: String, now: Date, calendar: Calendar) -> Date {
        if lower.contains("yesterday") {
            return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? calendar.startOfDay(for: now)
        }
        return calendar.startOfDay(for: now)
    }

    static func greetingAnswer() -> ChatAnswer {
        ChatAnswer(text: "Hi. Ask me about a file, a change, or how your day went, and I’ll answer from what Keeper knows on this Mac.", citations: [], route: .foundationModels)
    }

    static func commonAnswer(_ question: CommonQuestion) -> ChatAnswer {
        let text: String
        switch question {
        case .identity:
            text = "I’m Keeper, a local record keeper for this Mac. I watch the folders you allow, remember what changed, and answer from those records with the file and date as proof. I run on this Mac, not in the cloud."
        case .capabilities:
            text = "I can tell you what changed in your files, when it changed, and what a file said. I can sum up your day from file changes, commits, and system snapshots. Every answer from your records cites the file and date. Try: “What was the last changed file?” or “How was my day yesterday?”"
        case .privacy:
            text = "Your records and search index stay in one local file on this Mac. Answers use Apple’s on-device model by default. Nothing leaves this Mac unless you turn on your own API key in Settings and agree to send the question and matching records to that provider."
        case .usage:
            text = "Ask in plain words. Examples: “What was the last changed file?”, “What changed in README.md?”, “How was my day yesterday?”. If I have no record, I say so plainly instead of guessing."
        }
        return ChatAnswer(text: text, citations: [], route: .foundationModels)
    }
}

struct DaySummaryBuilder: Sendable {
    static func build(question: String, day: Date, evidence: DaySummaryEvidence, calendar: Calendar = .current) -> ChatAnswer {
        let dayLabel = Self.dayLabel(for: day, calendar: calendar)
        if evidence.isEmpty {
            let text = "I couldn't find a record for \(dayLabel) on this Mac. If you want, ask about a file name or a specific change and I’ll look for it."
            return ChatAnswer(text: text, citations: [], route: .foundationModels)
        }

        var paragraphs: [String] = []
        var citations: [Citation] = []

        // Gist first.
        var gistParts: [String] = []
        if !evidence.fileChanges.isEmpty {
            let count = evidence.fileChanges.count
            gistParts.append(count == 1 ? "1 file changed" : "\(count) files changed")
        }
        if !evidence.commits.isEmpty {
            let count = evidence.commits.count
            gistParts.append(count == 1 ? "1 commit was made" : "\(count) commits were made")
        }
        if !evidence.snapshots.isEmpty {
            gistParts.append("system snapshots were recorded")
        }
        let gist = "Here’s the gist for \(dayLabel): " + gistParts.joined(separator: ", ") + "."
        paragraphs.append(gist)

        // File changes.
        if !evidence.fileChanges.isEmpty {
            var lines: [String] = ["What changed:"]
            for change in evidence.fileChanges.prefix(6) {
                let when = change.eventTime.map { AnswerContextBuilder.formatDate($0) } ?? "time unknown"
                let name = URL(fileURLWithPath: change.path).lastPathComponent
                lines.append("- \(name) was updated at \(when).")
                let citation = Citation(kind: .file, path: change.path, eventDate: change.eventTime, eventDateText: when, chunkIndex: 0, snippet: change.summary)
                if !citations.contains(citation) { citations.append(citation) }
            }
            paragraphs.append(lines.joined(separator: "\n"))
        }

        // Commits.
        if !evidence.commits.isEmpty {
            var lines: [String] = ["Commits:"]
            for commit in evidence.commits.prefix(5) {
                let when = AnswerContextBuilder.formatDate(commit.authorDate)
                let files = commit.filesSummary.isEmpty ? "" : " Files: \(Self.shortFiles(commit.filesSummary))."
                lines.append("- \(commit.shortHash) \(commit.messageSubject) (\(when)).\(files)")
                let citation = Citation(kind: .gitCommit, path: commit.repoPath, eventDate: commit.authorDate, eventDateText: when, chunkIndex: 0, snippet: commit.messageSubject, commitHash: commit.commitHash, shortHash: commit.shortHash, repoPath: commit.repoPath, messageSubject: commit.messageSubject)
                if !citations.contains(citation) { citations.append(citation) }
            }
            paragraphs.append(lines.joined(separator: "\n"))
        }

        // Snapshots.
        if !evidence.snapshots.isEmpty {
            let latest = evidence.snapshots[0]
            let when = AnswerContextBuilder.formatDate(latest.capturedDate)
            let snapText = HybridChunkRetriever.snapshotSummaryText(latest)
            paragraphs.append("System snapshot at \(when): \(snapText)")
            let citation = Citation(kind: .systemSnapshot, path: "System snapshot", eventDate: latest.capturedDate, eventDateText: when, chunkIndex: 0, snippet: snapText)
            if !citations.contains(citation) { citations.append(citation) }
        }

        // Keep answer readable/bounded.
        let text = paragraphs.joined(separator: "\n\n")
        return ChatAnswer(text: String(text.prefix(1800)), citations: citations, route: .foundationModels)
    }

    static func dayLabel(for day: Date, calendar: Calendar) -> String {
        let start = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: Date())
        if start == today { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), start == yesterday { return "yesterday" }
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: start)
    }

    private static func shortFiles(_ summary: String) -> String {
        let parts = summary.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let shown = parts.prefix(3)
        let joined = shown.joined(separator: ", ")
        if parts.count > shown.count { return joined + ", and more" }
        return joined
    }
}

final class StoreDaySummaryProvider: @unchecked Sendable, DaySummaryProviding {
    private let store: SQLiteStore
    private let gitStore: GitStore?
    private let snapshotStore: (any SystemSnapshotStoring)?
    private let calendar: Calendar

    init(store: SQLiteStore, gitStore: GitStore?, snapshotStore: (any SystemSnapshotStoring)?, calendar: Calendar = .current) {
        self.store = store
        self.gitStore = gitStore
        self.snapshotStore = snapshotStore
        self.calendar = calendar
    }

    func daySummaryEvidence(for day: Date, policy: WatchPolicy) throws -> DaySummaryEvidence {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)

        var fileChanges: [DayFileChange] = []
        let events = (try? store.fetchEvents(limit: 1000)) ?? []
        for row in events {
            let when = Date(timeIntervalSince1970: row.eventTime)
            guard when >= start && when < end else { continue }
            guard policy.allows(path: row.path) else { continue }
            let name = URL(fileURLWithPath: row.path).lastPathComponent
            let summary = "\(name) \(row.eventKind)"
            // Deduplicate by path, keep latest
            if let idx = fileChanges.firstIndex(where: { $0.path == row.path }) {
                if (fileChanges[idx].eventTime ?? .distantPast) < when {
                    fileChanges[idx] = DayFileChange(path: row.path, eventTime: when, summary: summary)
                }
            } else {
                fileChanges.append(DayFileChange(path: row.path, eventTime: when, summary: summary))
            }
        }
        fileChanges.sort { ($0.eventTime ?? .distantPast) > ($1.eventTime ?? .distantPast) }

        var commits: [GitCommitEvidence] = []
        if let gitStore {
            let recent = (try? gitStore.fetchRecentCommits(limit: 200)) ?? []
            for commit in recent {
                guard commit.authorDate >= start && commit.authorDate < end else { continue }
                guard policy.allows(path: commit.repoPath) else { continue }
                let files = (try? gitStore.fetchCommitFiles(repoPath: commit.repoPath, commitHash: commit.commitHash, limit: 8)) ?? []
                let summary = files.prefix(5).map { f in
                    let a = f.additions.map(String.init) ?? "-"
                    let d = f.deletions.map(String.init) ?? "-"
                    return "\(f.filePath) (+\(a) -\(d))"
                }.joined(separator: "; ")
                commits.append(GitCommitEvidence(repoPath: commit.repoPath, commitHash: commit.commitHash, shortHash: commit.shortHash, authorName: commit.authorName, authorDate: commit.authorDate, messageSubject: commit.messageSubject, headBranch: commit.headBranch, filesChanged: commit.filesChanged, additions: commit.additions, deletions: commit.deletions, filesSummary: summary, score: 1.0, source: "day"))
            }
            commits.sort { $0.authorDate > $1.authorDate }
        }

        var snapshots: [SystemSnapshotRecord] = []
        if let snapshotStore {
            snapshots = (try? snapshotStore.fetchSystemSnapshots(from: start.timeIntervalSince1970, to: end.timeIntervalSince1970, limit: 5)) ?? []
            // Keep newest first (fetchSystemSnapshots already does, but be safe)
            snapshots.sort { $0.capturedAt > $1.capturedAt }
        }

        // If no file change events but we have indexed files with event times in range, include them.
        // (Lightweight fallback: helps "how was my day" when events table is sparse but index has records.)
        if fileChanges.isEmpty {
            // No extra query available; keep empty.
        }

        return DaySummaryEvidence(fileChanges: Array(fileChanges.prefix(10)), commits: Array(commits.prefix(10)), snapshots: Array(snapshots.prefix(3)))
    }
}

final class ChatService: @unchecked Sendable, ChatAnswering {
    private let settingsProvider: () -> ChatSettings
    private let policyProvider: () -> WatchPolicy
    private let retriever: any ChunkRetrieving
    private let fmProvider: any AnswerProvider
    private let byokProvider: any AnswerProvider
    private let contextBuilder: AnswerContextBuilder
    private let promptBuilder: PromptBuilder
    private let validator: AnswerCitationValidator
    private let daySummaryProvider: (any DaySummaryProviding)?
    private let nowProvider: () -> Date
    private let calendar: Calendar
    private let generationTimeoutSeconds: TimeInterval

    init(settingsProvider: @escaping () -> ChatSettings,
         policyProvider: @escaping () -> WatchPolicy,
         retriever: any ChunkRetrieving,
         fmProvider: any AnswerProvider = FoundationModelsAnswerProvider(),
         byokProvider: any AnswerProvider,
         contextBuilder: AnswerContextBuilder = AnswerContextBuilder(),
         promptBuilder: PromptBuilder = PromptBuilder(),
         validator: AnswerCitationValidator = AnswerCitationValidator(),
         daySummaryProvider: (any DaySummaryProviding)? = nil,
         nowProvider: @escaping () -> Date = Date.init,
         calendar: Calendar = .current,
         generationTimeoutSeconds: TimeInterval = ChatLimits.generationTimeoutSeconds) {
        self.settingsProvider = settingsProvider
        self.policyProvider = policyProvider
        self.retriever = retriever
        self.fmProvider = fmProvider
        self.byokProvider = byokProvider
        self.contextBuilder = contextBuilder
        self.promptBuilder = promptBuilder
        self.validator = validator
        self.daySummaryProvider = daySummaryProvider
        self.nowProvider = nowProvider
        self.calendar = calendar
        self.generationTimeoutSeconds = generationTimeoutSeconds
    }

    private static func withTimeout<T: Sendable>(seconds: TimeInterval, operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.001, seconds) * 1_000_000_000))
                throw ChatFailure.providerFailed("timeout")
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    func answer(question rawQuestion: String) async -> Result<ChatAnswer, ChatFailure> {
        let question = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else {
            return .failure(.emptyQuestion)
        }
        let boundedQuestion = String(question.prefix(ChatLimits.maxQuestionChars))

        let intent = ChatIntentRouter.detect(boundedQuestion, now: nowProvider(), calendar: calendar)
        switch intent {
        case .greeting:
            return .success(ChatIntentRouter.greetingAnswer())
        case .common(let question):
            return .success(ChatIntentRouter.commonAnswer(question))
        case .daySummary(let day):
            let policy = policyProvider()
            if let provider = daySummaryProvider {
                do {
                    let evidence = try provider.daySummaryEvidence(for: day, policy: policy)
                    if !evidence.isEmpty {
                        return .success(DaySummaryBuilder.build(question: boundedQuestion, day: day, evidence: evidence, calendar: calendar))
                    }
                    // No day evidence found: return friendly no-record without noisy retrieval failure.
                    return .success(DaySummaryBuilder.build(question: boundedQuestion, day: day, evidence: evidence, calendar: calendar))
                } catch {
                    // Fall through to retrieval-based answer as a best-effort backup.
                }
            }
            // No day-summary provider wired (older wiring/tests): fall back to normal retrieval.
        case .fileOrGeneral:
            break
        }

        let policy = policyProvider()
        let chunks: [RetrievedChunk]
        do {
            chunks = try retriever.retrieve(question: boundedQuestion, policy: policy)
        } catch let e as ChatFailure {
            return .failure(e)
        } catch {
            return .failure(.storeUnavailable(String(describing: error)))
        }

        guard !chunks.isEmpty else {
            return .failure(.noRecord)
        }

        let grounded = contextBuilder.build(from: chunks)
        guard !grounded.isEmpty else {
            return .failure(.noRecord)
        }

        let prompt = promptBuilder.build(question: boundedQuestion, groundedChunks: grounded)
        let settings = settingsProvider()
        let provider: any AnswerProvider
        switch settings.route {
        case .foundationModels:
            provider = fmProvider
        case .byok:
            provider = byokProvider
        }

        // Check availability before calling.
        if settings.route == .foundationModels && !provider.isAvailable() {
            return .failure(.foundationModelsUnavailable)
        }
        if settings.route == .byok {
            if !settings.byokEnabled { return .failure(.byokDisabled) }
            if !settings.byokDisclosureAcknowledged { return .failure(.byokDisclosureRequired) }
        }

        let timeout: TimeInterval = (settings.route == .byok) ? ChatLimits.byokTimeoutSeconds : generationTimeoutSeconds
        let rawAnswer: String
        do {
            rawAnswer = try await Self.withTimeout(seconds: timeout) {
                try await provider.generate(system: prompt.system, user: prompt.user)
            }
        } catch let e as ChatFailure {
            return .failure(e)
        } catch {
            if settings.route == .byok {
                return .failure(.byokRequestFailed("timeout"))
            }
            return .failure(.providerFailed(String(describing: error)))
        }

        let validation = validator.validate(answerText: rawAnswer, groundedChunks: grounded)
        if validation.isValid {
            // If model explicitly returned the no-record text, surface as no-record.
            if validation.normalizedAnswer == NoRecordAnswer.text {
                return .failure(.noRecord)
            }
            let display = validation.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !display.isEmpty else { return .failure(.invalidCitations) }
            return .success(ChatAnswer(text: display, citations: validation.citations, route: provider.route))
        } else {
            // Invalid/uncited answer => safe failure (no guess).
            return .failure(validation.failure ?? .invalidCitations)
        }
    }
}
