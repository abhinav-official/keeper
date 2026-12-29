import XCTest
@testable import Keeper

final class ChatServiceTests: XCTestCase {

    func testEmptyQuestionReturnsFailureWithoutModelCall() async {
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
        let retriever = FakeRetriever(result: .success([]))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "   ")
        XCTAssertEqual(result, .failure(.emptyQuestion))
        XCTAssertEqual(provider.generateCallCount, 0)
        XCTAssertEqual(retriever.callCount, 0)
    }

    func testCommonQuestionsAnswerWithoutRetrievalOrModel() async {
        let cases: [(String, String)] = [
            ("Who are you?", "Keeper"),
            ("WHo are you", "Keeper"),
            ("What can you do?", "changed"),
            ("help", "changed"),
            ("Is my data private?", "local"),
            ("How do I use you?", "Examples")
        ]
        for (question, needle) in cases {
            let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
            let retriever = FakeRetriever(result: .success([]))
            let service = makeService(retriever: retriever, fm: provider)
            let result = await service.answer(question: question)
            switch result {
            case .success(let answer):
                XCTAssertTrue(answer.text.contains(needle), "\(question): \(answer.text)")
                XCTAssertFalse(answer.text.contains(NoRecordAnswer.text), question)
                XCTAssertTrue(answer.citations.isEmpty, question)
            case .failure(let err):
                XCTFail("\(question) unexpected failure: \(err)")
            }
            XCTAssertEqual(provider.generateCallCount, 0, question)
            XCTAssertEqual(retriever.callCount, 0, question)
        }
    }

    func testFileQuestionStillGoesToRetrieval() async {
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
        let retriever = FakeRetriever(result: .success([]))
        let service = makeService(retriever: retriever, fm: provider)
        let result = await service.answer(question: "Who changed README.md?")
        XCTAssertEqual(result, .failure(.noRecord))
        XCTAssertEqual(retriever.callCount, 1)
    }

    func testCommonTypoAndVariantQuestionsAnswerDirectly() async {
        let cases: [(String, String)] = [
            ("Wo are you?", "Keeper"),
            ("Who are you exactly?", "Keeper"),
            ("Whst can you do?", "changed"),
            ("What can you do for me?", "changed"),
            ("help me", "changed"),
            ("Are you private?", "local"),
            ("Is my data privte?", "local"),
            ("How do I use this?", "Examples"),
            ("How do i use yu?", "Examples")
        ]
        for (question, needle) in cases {
            let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
            let retriever = FakeRetriever(result: .success([]))
            let service = makeService(retriever: retriever, fm: provider)
            let result = await service.answer(question: question)
            switch result {
            case .success(let answer):
                XCTAssertTrue(answer.text.contains(needle), "\(question): \(answer.text)")
                XCTAssertTrue(answer.citations.isEmpty, question)
            case .failure(let err):
                XCTFail("\(question) unexpected failure: \(err)")
            }
            XCTAssertEqual(provider.generateCallCount, 0, question)
            XCTAssertEqual(retriever.callCount, 0, question)
        }
    }

    func testFileQuestionsWithCommonWordsStillGoToRetrieval() async {
        for question in ["Who changed README.md?", "Help me find the file", "What is privacy in this document?"] {
            let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
            let retriever = FakeRetriever(result: .success([]))
            let service = makeService(retriever: retriever, fm: provider)
            let result = await service.answer(question: question)
            XCTAssertEqual(result, .failure(.noRecord), question)
            XCTAssertEqual(retriever.callCount, 1, question)
        }
    }

    func testNoRecordSkipsModelAndReturnsNoRecord() async {
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "should not be used")
        let retriever = FakeRetriever(result: .success([]))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What did I change?")
        XCTAssertEqual(result, .failure(.noRecord))
        XCTAssertEqual(provider.generateCallCount, 0)
        XCTAssertEqual(retriever.callCount, 1)
    }

    func testHappyPathReturnsCitedAnswer() async {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let dateText = AnswerContextBuilder.formatDate(date)
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "changed alpha", eventTime: date, score: 1, source: "hybrid")]
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "You changed alpha. [cite: /tmp/a.md | \(dateText)]")
        let retriever = FakeRetriever(result: .success(chunks))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        switch result {
        case .success(let answer):
            XCTAssertTrue(answer.text.contains("alpha"))
            XCTAssertEqual(answer.citations.count, 1)
            XCTAssertEqual(answer.citations.first?.path, "/tmp/a.md")
            XCTAssertEqual(answer.route, .foundationModels)
        case .failure(let err):
            XCTFail("unexpected failure: \(err)")
        }
        XCTAssertEqual(provider.generateCallCount, 1)
    }

    func testUncitedSingleChunkAnswerInfersCitation() async {
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "changed alpha", eventTime: Date(timeIntervalSince1970: 1_700_000_000), score: 1, source: "fts")]
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "You changed alpha.")
        let retriever = FakeRetriever(result: .success(chunks))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        switch result {
        case .success(let answer):
            XCTAssertEqual(answer.text, "You changed alpha.")
            XCTAssertEqual(answer.citations.count, 1)
            XCTAssertEqual(answer.citations.first?.path, "/tmp/a.md")
        case .failure(let err):
            XCTFail("unexpected failure: \(err)")
        }
    }

    func testUncitedMultiChunkAnswerFallsBackToTopCitation() async {
        let chunks = [
            RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "alpha", eventTime: Date(timeIntervalSince1970: 1_700_000_000), score: 1, source: "fts"),
            RetrievedChunk(path: "/tmp/b.md", chunkIndex: 0, text: "beta", eventTime: Date(timeIntervalSince1970: 1_700_000_100), score: 0.9, source: "fts")
        ]
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "Something changed.")
        let retriever = FakeRetriever(result: .success(chunks))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        switch result {
        case .success(let answer):
            XCTAssertEqual(answer.text, "Something changed.")
            XCTAssertEqual(answer.citations.first?.path, "/tmp/a.md")
        case .failure(let err):
            XCTFail("unexpected failure: \(err)")
        }
    }

    func testFoundationModelsUnavailableReturnsPlainFailure() async {
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "changed alpha", eventTime: nil, score: 1, source: "fts")]
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "", available: false)
        let retriever = FakeRetriever(result: .success(chunks))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        XCTAssertEqual(result, .failure(.foundationModelsUnavailable))
        XCTAssertEqual(provider.generateCallCount, 0) // no call when unavailable
    }

    func testIndexUnavailableIsSurfaced() async {
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "x")
        let retriever = FakeRetriever(result: .failure(.indexUnavailable))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        XCTAssertEqual(result, .failure(.indexUnavailable))
        XCTAssertEqual(provider.generateCallCount, 0)
    }

    func testModelNoRecordTextBecomesNoRecordFailure() async {
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "alpha", eventTime: nil, score: 1, source: "fts")]
        let provider = FakeAnswerProvider(route: .foundationModels, answer: NoRecordAnswer.text)
        let retriever = FakeRetriever(result: .success(chunks))
        let service = makeService(retriever: retriever, fm: provider)

        let result = await service.answer(question: "What changed?")
        XCTAssertEqual(result, .failure(.noRecord))
    }

    func testPolicyIsPassedToRetriever() async {
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: ["/allowed"], pausedFolderPaths: ["/allowed/paused"], excludedPaths: ["/allowed/excluded"])
        let provider = FakeAnswerProvider(route: .foundationModels, answer: "nope")
        let retriever = FakeRetriever(result: .success([]))
        let service = ChatService(
            settingsProvider: { ChatSettings.default },
            policyProvider: { policy },
            retriever: retriever,
            fmProvider: provider,
            byokProvider: FakeAnswerProvider(route: .byok, answer: "")
        )

        _ = await service.answer(question: "what was in my budget?")
        XCTAssertEqual(retriever.lastPolicy, policy)
    }

    func testBYOKRouteUsesBYOKProvider() async {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let dateText = AnswerContextBuilder.formatDate(date)
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "alpha", eventTime: date, score: 1, source: "hybrid")]
        let fm = FakeAnswerProvider(route: .foundationModels, answer: "fm")
        let byok = FakeAnswerProvider(route: .byok, answer: "BYOK answer [cite: /tmp/a.md | \(dateText)]")
        let retriever = FakeRetriever(result: .success(chunks))
        let settings = ChatSettings(route: .byok, byokEnabled: true, byokDisclosureAcknowledged: true, byokEndpoint: "https://example.com", byokModel: "m")
        let service = ChatService(
            settingsProvider: { settings },
            policyProvider: { WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/"], pausedFolderPaths: [], excludedPaths: []) },
            retriever: retriever,
            fmProvider: fm,
            byokProvider: byok
        )

        let result = await service.answer(question: "What changed?")
        guard case .success(let answer) = result else { return XCTFail("expected success") }
        XCTAssertEqual(answer.route, .byok)
        XCTAssertEqual(fm.generateCallCount, 0)
        XCTAssertEqual(byok.generateCallCount, 1)
    }

    func testSlowProviderTimesOutFast() async {
        let chunks = [RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "alpha", eventTime: nil, score: 1, source: "fts")]
        let service = ChatService(
            settingsProvider: { ChatSettings.default },
            policyProvider: { WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/"], pausedFolderPaths: [], excludedPaths: []) },
            retriever: FakeRetriever(result: .success(chunks)),
            fmProvider: SlowAnswerProvider(),
            byokProvider: FakeAnswerProvider(route: .byok, answer: ""),
            generationTimeoutSeconds: 0.1
        )
        let start = Date()
        let result = await service.answer(question: "What changed?")
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
        XCTAssertEqual(result, .failure(.providerFailed("timeout")))
    }

    // MARK: - helpers

    private func makeService(retriever: FakeRetriever, fm: FakeAnswerProvider, settings: ChatSettings = .default) -> ChatService {
        ChatService(
            settingsProvider: { settings },
            policyProvider: { WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/"], pausedFolderPaths: [], excludedPaths: []) },
            retriever: retriever,
            fmProvider: fm,
            byokProvider: FakeAnswerProvider(route: .byok, answer: "")
        )
    }
}

private final class FakeRetriever: ChunkRetrieving, @unchecked Sendable {
    let result: Result<[RetrievedChunk], ChatFailure>
    private(set) var callCount = 0
    private(set) var lastPolicy: WatchPolicy?
    private(set) var lastQuestion: String?

    init(result: Result<[RetrievedChunk], ChatFailure>) { self.result = result }

    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk] {
        callCount += 1
        lastQuestion = question
        lastPolicy = policy
        return try result.get()
    }
}

private final class FakeAnswerProvider: AnswerProvider, @unchecked Sendable {
    let route: AnswerRouteKind
    let answer: String
    let available: Bool
    let error: Error?
    private(set) var generateCallCount = 0

    init(route: AnswerRouteKind, answer: String, available: Bool = true, error: Error? = nil) {
        self.route = route
        self.answer = answer
        self.available = available
        self.error = error
    }

    func isAvailable() -> Bool { available }

    func generate(system: String, user: String) async throws -> String {
        generateCallCount += 1
        if let error { throw error }
        return answer
    }
}

private final class SlowAnswerProvider: AnswerProvider, @unchecked Sendable {
    let route: AnswerRouteKind = .foundationModels
    func isAvailable() -> Bool { true }
    func generate(system: String, user: String) async throws -> String {
        try await Task.sleep(nanoseconds: 5_000_000_000)
        return "late"
    }
}
