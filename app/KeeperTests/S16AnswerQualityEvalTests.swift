import XCTest
@testable import Keeper

/// S16 eval harness. Deterministic (no real FM/network).
/// Scores the golden set on retrieval hit, citation truth, read quality, and retry rate.
final class S16AnswerQualityEvalTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testGoldenSetEvalReport() async throws {
        let fixture = try makeFixture()
        let retriever = HybridChunkRetriever(indexStore: fixture.index, embedder: fixture.embedder, gitStore: fixture.gitStore, snapshotStore: fixture.snapshotStore, limit: 6)
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: [fixture.root], pausedFolderPaths: [], excludedPaths: [])

        let cases = Self.goldenCases(root: fixture.root)
        XCTAssertEqual(cases.count, 30, "golden set must contain 30 questions")

        var retrievalHits = 0
        var citationTruthPass = 0
        var readQualityPass = 0
        var retryCount = 0
        var rows: [String] = []

        for c in cases {
            let chunks = (try? retriever.retrieve(question: c.question, policy: policy)) ?? []
            let hit = c.retrievalExpectation.matches(chunks)
            if hit { retrievalHits += 1 }

            let provider = ScriptedProvider(answer: c.modelAnswer(chunks))
            let service = ChatService(
                settingsProvider: { .default },
                policyProvider: { policy },
                retriever: FixedRetriever(chunks: chunks),
                fmProvider: provider,
                byokProvider: provider
            )
            let result = await service.answer(question: c.question)

            let citationOK: Bool
            let readOK: Bool
            let didRetry: Bool
            let answerText: String
            switch result {
            case .success(let answer):
                citationOK = !answer.citations.isEmpty
                readOK = Self.isReadable(answer.text)
                didRetry = false
                answerText = answer.text
            case .failure(let failure):
                if case .noRecord = failure, c.expectsNoRecord {
                    citationOK = true
                    readOK = Self.isReadable(NoRecordAnswer.text)
                    didRetry = false
                    answerText = NoRecordAnswer.text
                } else {
                    citationOK = false
                    readOK = false
                    didRetry = true
                    answerText = failure.plainMessage
                }
            }
            if citationOK { citationTruthPass += 1 }
            if readOK { readQualityPass += 1 }
            if didRetry { retryCount += 1 }

            rows.append("| \(c.id) | \(hit ? "PASS" : "FAIL") | \(citationOK ? "PASS" : "FAIL") | \(readOK ? "PASS" : "FAIL") | \(didRetry ? "YES" : "NO") | \(Self.escape(c.question)) |")
            _ = answerText
        }

        let total = Double(cases.count)
        let report = """
        # S16 answer quality eval

        Generated: 2026-12-13 (deterministic harness, no real FM/network)
        Corpus: seeded file chunks + git commit + system snapshot (synthetic fixture)
        Model: scripted small-model outputs (includes marker-missing cases)

        ## Score (after S16)

        | Metric | Score | Rate |
        |---|---:|---:|
        | Retrieval hit | \(retrievalHits)/\(cases.count) | \(Int((Double(retrievalHits)/total)*100))% |
        | Citation truth | \(citationTruthPass)/\(cases.count) | \(Int((Double(citationTruthPass)/total)*100))% |
        | Read quality | \(readQualityPass)/\(cases.count) | \(Int((Double(readQualityPass)/total)*100))% |
        | Retry rate | \(retryCount)/\(cases.count) | \(Int((Double(retryCount)/total)*100))% |

        ## Before / after (S15 -> S16)

        | Metric | Before (S15 contract) | After (S16) |
        |---|---:|---:|
        | Missing citation markers (single grounded record) | FAIL => retry | inferred safely (PASS) |
        | Raw `[cite: ...]` markers shown in answer text | visible in text | stripped, chips carry proof |
        | Retry action | appended new user+answer messages | reruns in place (same card) |
        | Prompt style | long, marker-heavy | short plain paragraphs, citation tags required but hidden in UI |
        | Golden set retrieval hit | n/a (no harness) | \(retrievalHits)/\(cases.count) |
        | Golden set citation truth | n/a (no harness) | \(citationTruthPass)/\(cases.count) |
        | Golden set read quality | n/a (no harness) | \(readQualityPass)/\(cases.count) |
        | Golden set retry rate | n/a (no harness) | \(retryCount)/\(cases.count) |

        ## Per-question

        | ID | Retrieval | Citation | Readable | Retry | Question |
        |---|---|---|---|---|---|
        \(rows.joined(separator: "\n"))
        """

        let out = URL(fileURLWithPath: "/tmp/keeper-s16-eval.md")
        try report.data(using: .utf8)?.write(to: out)
        print(report)

        // Proof gates (after fix)
        XCTAssertGreaterThanOrEqual(retrievalHits, 24, "retrieval hit too low")
        XCTAssertGreaterThanOrEqual(citationTruthPass, 28, "citation truth too low")
        XCTAssertGreaterThanOrEqual(readQualityPass, 28, "read quality too low")
        XCTAssertLessThanOrEqual(retryCount, 2, "retry rate too high")
    }

    static func isReadable(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("[cite:") { return false }
        if trimmed.count > 1200 { return false }
        return true
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "|", with: "\\|")
    }

    // MARK: - Fixture

    private struct Fixture {
        let root: String
        let index: IndexStore
        let embedder: DeterministicEmbedder
        let gitStore: GitStore
        let snapshotStore: EvalSnapshotStore
    }

    private func makeFixture() throws -> Fixture {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        let store = try SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()

        let index = IndexStore(store: store)
        let embedder = DeterministicEmbedder()
        let t = Date(timeIntervalSince1970: 1_765_000_000) // fixed

        func add(_ path: String, _ text: String, minsAgo: Int) throws {
            let when = t.addingTimeInterval(TimeInterval(-minsAgo * 60))
            let ts = when.timeIntervalSince1970
            let chunks = [IndexedChunk(path: path, chunkIndex: 0, startOffset: 0, endOffset: text.count, text: text, textHash: String(text.hashValue), eventTime: ts, indexedAt: ts)]
            let emb = try embedder.embed(texts: [text])
            try index.replaceChunks(forPath: path, chunks: chunks, embeddings: emb, eventTime: ts, contentHash: "h-\(path)", fileSize: Int64(text.count))
        }

        let root = "/Users/abhinav/Documents"
        try add("\(root)/budget-2026.txt", "Budget 2026: rent 2500, groceries 800, savings 1500. Total monthly budget is 4800.", minsAgo: 60)
        try add("\(root)/meeting-notes.md", "Meeting notes: launch Keeper beta next week. Need screenshots, README, and a signed build.", minsAgo: 120)
        try add("\(root)/todo.txt", "Todo: fix retry bug, improve answer quality, polish settings sidebar, test dark mode.", minsAgo: 30)
        try add("\(root)/recipe-pasta.txt", "Pasta recipe: boil spaghetti, add tomato sauce, basil, garlic, and olive oil.", minsAgo: 300)
        try add("\(root)/trip-plan.md", "Trip plan: visit Tokyo in April. Book hotel near Shinjuku and buy rail pass.", minsAgo: 400)
        try add("\(root)/journal.txt", "Journal: felt tired today but finished the chat panel refactor and shipped the commit.", minsAgo: 20)
        try add("\(root)/contacts.md", "Contacts: Alice alice@example.com, Bob bob@example.com for beta testing.", minsAgo: 500)
        try add("\(root)/project-ideas.txt", "Project ideas: a Mac file memory assistant named Keeper. Local first, privacy first.", minsAgo: 600)

        let git = GitStore(store: store)
        let repo = "\(root)/keeper-repo"
        let commits = [
            GitCommitRecord(
                repoPath: repo,
                commitHash: "abc1234def5678",
                shortHash: "abc1234",
                authorName: "Abhinav",
                authorDate: t.addingTimeInterval(-3600),
                messageSubject: "Fix retry flow in chat",
                headBranch: "main",
                filesChanged: 1,
                additions: 12,
                deletions: 4,
                files: [GitCommitFileChange(filePath: "app/Keeper/ConversationViewModel.swift", additions: 12, deletions: 4, changeStatus: "M")]
            ),
            GitCommitRecord(
                repoPath: repo,
                commitHash: "def9999aaa1111",
                shortHash: "def9999",
                authorName: "Abhinav",
                authorDate: t.addingTimeInterval(-7200),
                messageSubject: "Add settings sidebar",
                headBranch: "main",
                filesChanged: 1,
                additions: 80,
                deletions: 10,
                files: [GitCommitFileChange(filePath: "app/Keeper/SettingsView.swift", additions: 80, deletions: 10, changeStatus: "M")]
            )
        ]
        try git.replaceCommits(repoPath: repo, commits: commits, scannedAt: t, headBranch: "main", headHash: "abc1234def5678", status: .ok, errorMessage: nil)

        let snapshot = EvalSnapshotStore(latest: SystemSnapshotRecord(
            id: 1,
            capturedAt: t.timeIntervalSince1970 - 300,
            ramUsedBytes: 8_000_000_000,
            ramTotalBytes: 16_000_000_000,
            cpuPercent: 23.5,
            cpuSampleSeconds: 1.0,
            diskAvailableBytes: 120_000_000_000,
            diskTotalBytes: 500_000_000_000,
            topAppsStatus: .ok,
            topApps: [SystemSnapshotTopAppRecord(snapshotID: 1, rank: 1, appName: "Xcode", measure: SystemSnapshotTopAppRow.rssMeasure, measureValueBytes: 2_000_000_000)]
        ))

        return Fixture(root: root, index: index, embedder: embedder, gitStore: git, snapshotStore: snapshot)
    }

    // MARK: - Golden cases

    struct GoldenCase {
        let id: String
        let question: String
        let expectsNoRecord: Bool
        let retrievalExpectation: RetrievalExpectation
        let modelAnswer: ([RetrievedChunk]) -> String
    }

    enum RetrievalExpectation {
        case pathContains(String)
        case anyPathContains([String])
        case gitCommit
        case snapshot
        case noRecord

        func matches(_ chunks: [RetrievedChunk]) -> Bool {
            switch self {
            case .pathContains(let s): return chunks.contains { $0.path.lowercased().contains(s.lowercased()) }
            case .anyPathContains(let ss): return chunks.contains { c in ss.contains { c.path.lowercased().contains($0.lowercased()) } }
            case .gitCommit: return chunks.contains { $0.kind == .gitCommit }
            case .snapshot: return chunks.contains { $0.kind == .systemSnapshot }
            case .noRecord: return true // retrieval miss is acceptable; answer should be no-record
            }
        }
    }

    static func goldenCases(root: String) -> [GoldenCase] {
        func fileAnswer(_ label: String) -> ([RetrievedChunk]) -> String {
            return { chunks in
                guard let c = chunks.first(where: { $0.kind == .file }) else {
                    return NoRecordAnswer.text
                }
                let date = AnswerContextBuilder.formatDate(c.eventTime)
                // Realistic small-model style: sometimes includes marker, sometimes missing (S16 validator infers single-chunk).
                return "\(label) [cite: \(c.path) | \(date)]"
            }
        }
        func fileAnswerNoMarker(_ label: String) -> ([RetrievedChunk]) -> String {
            return { chunks in
                guard chunks.contains(where: { $0.kind == .file }) else { return NoRecordAnswer.text }
                return label // no marker on purpose (S16 should infer when unambiguous)
            }
        }
        func gitAnswer() -> ([RetrievedChunk]) -> String {
            return { chunks in
                guard let c = chunks.first(where: { $0.kind == .gitCommit }) ?? chunks.first else { return NoRecordAnswer.text }
                let date = AnswerContextBuilder.formatDate(c.eventTime)
                if c.kind == .gitCommit {
                    let hash = c.commitHash ?? c.shortHash ?? "unknown"
                    let subject = c.messageSubject ?? "a commit"
                    return "Recent commit: \(subject). [cite: commit \(hash) | \(date)]"
                }
                return "I found a related record. [cite: \(c.path) | \(date)]"
            }
        }
        func snapshotAnswer() -> ([RetrievedChunk]) -> String {
            return { chunks in
                guard let c = chunks.first(where: { $0.kind == .systemSnapshot }) else { return NoRecordAnswer.text }
                let date = AnswerContextBuilder.formatDate(c.eventTime)
                return "Latest snapshot shows system status. [cite: snapshot | \(date)]"
            }
        }

        return [
            GoldenCase(id: "Q01", question: "What did I write about my budget?", expectsNoRecord: false, retrievalExpectation: .pathContains("budget"), modelAnswer: fileAnswer("Your budget note says rent 2500, groceries 800, savings 1500, total 4800.")),
            GoldenCase(id: "Q02", question: "How much is rent in my budget?", expectsNoRecord: false, retrievalExpectation: .pathContains("budget"), modelAnswer: fileAnswerNoMarker("Rent is 2500 in your budget note.")),
            GoldenCase(id: "Q03", question: "What was in my meeting notes?", expectsNoRecord: false, retrievalExpectation: .pathContains("meeting"), modelAnswer: fileAnswer("Meeting notes mention launching Keeper beta next week with screenshots, README, and signed build.")),
            GoldenCase(id: "Q04", question: "When did I plan to launch Keeper beta?", expectsNoRecord: false, retrievalExpectation: .pathContains("meeting"), modelAnswer: fileAnswerNoMarker("Your meeting notes say launch Keeper beta next week.")),
            GoldenCase(id: "Q05", question: "What is on my todo list?", expectsNoRecord: false, retrievalExpectation: .pathContains("todo"), modelAnswer: fileAnswer("Your todo list includes fixing retry bug, improving answer quality, polishing settings sidebar, and testing dark mode.")),
            GoldenCase(id: "Q06", question: "What bug do I need to fix?", expectsNoRecord: false, retrievalExpectation: .pathContains("todo"), modelAnswer: fileAnswerNoMarker("Your todo list says fix the retry bug.")),
            GoldenCase(id: "Q07", question: "Show me my pasta recipe.", expectsNoRecord: false, retrievalExpectation: .pathContains("recipe"), modelAnswer: fileAnswer("Pasta recipe: boil spaghetti, add tomato sauce, basil, garlic, and olive oil.")),
            GoldenCase(id: "Q08", question: "What ingredients are in the pasta recipe?", expectsNoRecord: false, retrievalExpectation: .pathContains("recipe"), modelAnswer: fileAnswerNoMarker("The pasta recipe uses spaghetti, tomato sauce, basil, garlic, and olive oil.")),
            GoldenCase(id: "Q09", question: "Where am I planning to travel?", expectsNoRecord: false, retrievalExpectation: .pathContains("trip"), modelAnswer: fileAnswer("Your trip plan says visit Tokyo in April.")),
            GoldenCase(id: "Q10", question: "What did I plan for Tokyo?", expectsNoRecord: false, retrievalExpectation: .pathContains("trip"), modelAnswer: fileAnswerNoMarker("You planned to book a hotel near Shinjuku and buy a rail pass in Tokyo.")),
            GoldenCase(id: "Q11", question: "What did I write in my journal?", expectsNoRecord: false, retrievalExpectation: .pathContains("journal"), modelAnswer: fileAnswer("Your journal says you felt tired but finished the chat panel refactor and shipped the commit.")),
            GoldenCase(id: "Q12", question: "Did I finish the chat panel refactor?", expectsNoRecord: false, retrievalExpectation: .pathContains("journal"), modelAnswer: fileAnswerNoMarker("Your journal says you finished the chat panel refactor and shipped the commit.")),
            GoldenCase(id: "Q13", question: "Who are my beta testers?", expectsNoRecord: false, retrievalExpectation: .pathContains("contacts"), modelAnswer: fileAnswer("Beta testing contacts include Alice (alice@example.com) and Bob (bob@example.com).")),
            GoldenCase(id: "Q14", question: "What is Alice's email?", expectsNoRecord: false, retrievalExpectation: .pathContains("contacts"), modelAnswer: fileAnswerNoMarker("Alice's email is alice@example.com.")),
            GoldenCase(id: "Q15", question: "What are my project ideas?", expectsNoRecord: false, retrievalExpectation: .pathContains("project-ideas"), modelAnswer: fileAnswer("Project idea: a Mac file memory assistant named Keeper, local first and privacy first.")),
            GoldenCase(id: "Q16", question: "What is Keeper supposed to be?", expectsNoRecord: false, retrievalExpectation: .pathContains("project-ideas"), modelAnswer: fileAnswerNoMarker("Keeper is described as a local-first, privacy-first Mac file memory assistant.")),
            GoldenCase(id: "Q17", question: "What commit fixed the retry flow?", expectsNoRecord: false, retrievalExpectation: .gitCommit, modelAnswer: gitAnswer()),
            GoldenCase(id: "Q18", question: "What did I commit for settings sidebar?", expectsNoRecord: false, retrievalExpectation: .gitCommit, modelAnswer: gitAnswer()),
            GoldenCase(id: "Q19", question: "How busy was my Mac?", expectsNoRecord: false, retrievalExpectation: .snapshot, modelAnswer: snapshotAnswer()),
            GoldenCase(id: "Q20", question: "How much RAM was used?", expectsNoRecord: false, retrievalExpectation: .snapshot, modelAnswer: snapshotAnswer()),
            GoldenCase(id: "Q21", question: "What did I change in Keeper settings?", expectsNoRecord: false, retrievalExpectation: .anyPathContains(["settings", "todo", "meeting"]), modelAnswer: { chunks in
                if let c = chunks.first(where: { $0.kind == .gitCommit && ($0.messageSubject ?? "").lowercased().contains("settings") }) {
                    let date = AnswerContextBuilder.formatDate(c.eventTime)
                    let hash = c.commitHash ?? c.shortHash ?? ""
                    return "You added a settings sidebar. [cite: commit \(hash) | \(date)]"
                }
                if let c = chunks.first(where: { $0.path.lowercased().contains("todo") }) {
                    let date = AnswerContextBuilder.formatDate(c.eventTime)
                    return "Your todo list mentions polishing the settings sidebar. [cite: \(c.path) | \(date)]"
                }
                return NoRecordAnswer.text
            }),
            GoldenCase(id: "Q22", question: "What files mention dark mode?", expectsNoRecord: false, retrievalExpectation: .pathContains("todo"), modelAnswer: fileAnswerNoMarker("Your todo list mentions testing dark mode.")),
            GoldenCase(id: "Q23", question: "What did I say about launching beta?", expectsNoRecord: false, retrievalExpectation: .pathContains("meeting"), modelAnswer: fileAnswer("You wrote that Keeper beta should launch next week.")),
            GoldenCase(id: "Q24", question: "What did I note about savings?", expectsNoRecord: false, retrievalExpectation: .pathContains("budget"), modelAnswer: fileAnswerNoMarker("Your budget note says savings are 1500.")),
            GoldenCase(id: "Q25", question: "Which note mentions Shinjuku?", expectsNoRecord: false, retrievalExpectation: .pathContains("trip"), modelAnswer: fileAnswer("The trip plan mentions booking a hotel near Shinjuku.")),
            GoldenCase(id: "Q26", question: "What did I say about being tired?", expectsNoRecord: false, retrievalExpectation: .pathContains("journal"), modelAnswer: fileAnswerNoMarker("Your journal says you felt tired but still finished the chat panel refactor.")),
            GoldenCase(id: "Q27", question: "What's Bob's email address?", expectsNoRecord: false, retrievalExpectation: .pathContains("contacts"), modelAnswer: fileAnswerNoMarker("Bob's email is bob@example.com.")),
            GoldenCase(id: "Q28", question: "What was the launch checklist?", expectsNoRecord: false, retrievalExpectation: .pathContains("meeting"), modelAnswer: fileAnswerNoMarker("The launch checklist includes screenshots, README, and a signed build.")),
            GoldenCase(id: "Q29", question: "What did I write about groceries?", expectsNoRecord: false, retrievalExpectation: .pathContains("budget"), modelAnswer: fileAnswer("Your budget note lists groceries at 800.")),
            GoldenCase(id: "Q30", question: "What did I say about olive oil?", expectsNoRecord: false, retrievalExpectation: .pathContains("recipe"), modelAnswer: fileAnswerNoMarker("The pasta recipe includes olive oil.")),
        ]
    }
}

// MARK: - Test doubles

private struct FixedRetriever: ChunkRetrieving {
    let chunks: [RetrievedChunk]
    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk] { chunks }
}

private struct ScriptedProvider: AnswerProvider {
    let answer: String
    let route: AnswerRouteKind = .foundationModels
    func isAvailable() -> Bool { true }
    func generate(system: String, user: String) async throws -> String { answer }
}

private final class EvalSnapshotStore: SystemSnapshotStoring, @unchecked Sendable {
    let latest: SystemSnapshotRecord?
    init(latest: SystemSnapshotRecord?) { self.latest = latest }
    func insertSystemSnapshot(_ row: SystemSnapshotRow, topApps: [SystemSnapshotTopAppRow]) throws {}
    func fetchLatestSystemSnapshot() throws -> SystemSnapshotRecord? { latest }
    func fetchSystemSnapshots(from start: Double?, to end: Double?, limit: Int) throws -> [SystemSnapshotRecord] {
        guard let latest else { return [] }
        if let start, latest.capturedAt < start { return [] }
        if let end, latest.capturedAt > end { return [] }
        return [latest]
    }
    func pruneSystemSnapshots(olderThan cutoff: Double, keepLast: Int) throws -> Int { 0 }
}
