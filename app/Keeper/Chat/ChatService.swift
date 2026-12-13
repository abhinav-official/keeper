import Foundation

protocol ChatAnswering: Sendable {
    func answer(question: String) async -> Result<ChatAnswer, ChatFailure>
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

    init(settingsProvider: @escaping () -> ChatSettings,
         policyProvider: @escaping () -> WatchPolicy,
         retriever: any ChunkRetrieving,
         fmProvider: any AnswerProvider = FoundationModelsAnswerProvider(),
         byokProvider: any AnswerProvider,
         contextBuilder: AnswerContextBuilder = AnswerContextBuilder(),
         promptBuilder: PromptBuilder = PromptBuilder(),
         validator: AnswerCitationValidator = AnswerCitationValidator()) {
        self.settingsProvider = settingsProvider
        self.policyProvider = policyProvider
        self.retriever = retriever
        self.fmProvider = fmProvider
        self.byokProvider = byokProvider
        self.contextBuilder = contextBuilder
        self.promptBuilder = promptBuilder
        self.validator = validator
    }

    private static func withTimeout<T: Sendable>(seconds: TimeInterval, operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(1, seconds) * 1_000_000_000))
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

        let timeout: TimeInterval = (settings.route == .byok) ? ChatLimits.byokTimeoutSeconds : ChatLimits.generationTimeoutSeconds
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
