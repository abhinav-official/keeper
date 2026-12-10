import Foundation

/// Real MiniLM embedder (all-MiniLM-L6-v2, quantized ONNX, 384 dims).
/// - Model assets are bundled in app Resources/Models/all-MiniLM-L6-v2/.
/// - Tokenization is WordPiece (pure Swift) using bundled vocab.txt.
/// - Inference runtime: ONNX Runtime (vendored, pinned) via C shim, in-process.
/// - No model server, no network at run time. (D-005 rule 1)
/// - If model assets are missing or runtime cannot load, throws modelUnavailable (never silent swap). (D-005 rule 6)
/// D-005 limit tension: plan uses 256-token chunks (model max) not "about 512 tokens".
final class MiniLMEmbedder: EmbeddingProvider, @unchecked Sendable {
    let modelName = "all-MiniLM-L6-v2-quantized-onnx"
    let dimension = 384
    let maxTokens = 256

    private let modelURL: URL?
    private let vocabURL: URL?
    private let lock = NSLock()
    private var vocabLoaded = false
    private var sessionLoaded = false
    private var vocab: [String: Int32] = [:]
    private var unkID: Int32 = 100
    private var clsID: Int32 = 101
    private var sepID: Int32 = 102
    private var padID: Int32 = 0
    private var session: OpaquePointer?

    init(bundle: Bundle = .main, modelSubdirectory: String = "Models/all-MiniLM-L6-v2") {
        self.modelURL = bundle.url(forResource: "model_quantized", withExtension: "onnx", subdirectory: modelSubdirectory)
            ?? bundle.url(forResource: "model_quantized", withExtension: "onnx")
        self.vocabURL = bundle.url(forResource: "vocab", withExtension: "txt", subdirectory: modelSubdirectory)
            ?? bundle.url(forResource: "vocab", withExtension: "txt")
    }

    init(modelURL: URL?, vocabURL: URL?) {
        self.modelURL = modelURL
        self.vocabURL = vocabURL
    }

    deinit {
        lock.lock()
        let s = session
        session = nil
        lock.unlock()
        if let s {
            ortshim_destroy(s)
        }
    }

    var hasBundledAssets: Bool {
        guard let modelURL, let vocabURL else { return false }
        return FileManager.default.fileExists(atPath: modelURL.path) && FileManager.default.fileExists(atPath: vocabURL.path)
    }

    func loadIfNeeded() throws {
        try loadVocabIfNeeded()
        try loadSessionIfNeeded()
    }

    func loadIfNeededForTokenizationOnly() throws {
        try loadVocabIfNeeded()
    }

    func embed(texts: [String]) throws -> [[Float]] {
        try loadIfNeeded()
        guard !texts.isEmpty else { return [] }

        var out: [[Float]] = []
        out.reserveCapacity(texts.count)

        // Serialize inference (ORT session is not assumed thread-safe here; we keep it simple/safe).
        lock.lock()
        let vocab = self.vocab
        let unk = self.unkID
        let cls = self.clsID
        let sep = self.sepID
        let pad = self.padID
        let maxTokens = self.maxTokens
        let sessionPtr = self.session
        lock.unlock()

        guard let sessionPtr else {
            throw EmbeddingProviderError.modelUnavailable("ONNX Runtime session is not loaded")
        }

        for text in texts {
            let ids = Self.tokenize(text: text, vocab: vocab, unkID: unk, clsID: cls, sepID: sep, maxTokens: maxTokens)
            let vector = try Self.runInference(session: sessionPtr, ids: ids, padID: pad, dimension: dimension)
            out.append(vector)
        }
        return out
    }

    func tokenizeForTest(_ text: String) throws -> [Int32] {
        try loadVocabIfNeeded()
        lock.lock()
        let vocab = self.vocab
        let unk = self.unkID; let cls = self.clsID; let sep = self.sepID
        let maxTokens = self.maxTokens
        lock.unlock()
        return Self.tokenize(text: text, vocab: vocab, unkID: unk, clsID: cls, sepID: sep, maxTokens: maxTokens)
    }

    // MARK: - Loading

    private func loadVocabIfNeeded() throws {
        lock.lock()
        if vocabLoaded { lock.unlock(); return }
        lock.unlock()

        guard let vocabURL, FileManager.default.fileExists(atPath: vocabURL.path) else {
            throw EmbeddingProviderError.modelUnavailable("MiniLM vocab.txt not found in app bundle (expected Models/all-MiniLM-L6-v2/vocab.txt)")
        }
        let loaded = try Self.loadVocab(url: vocabURL)

        lock.lock()
        if !vocabLoaded {
            self.vocab = loaded
            self.unkID = loaded["[UNK]"] ?? 100
            self.clsID = loaded["[CLS]"] ?? 101
            self.sepID = loaded["[SEP]"] ?? 102
            self.padID = loaded["[PAD]"] ?? 0
            self.vocabLoaded = true
        }
        lock.unlock()
    }

    private func loadSessionIfNeeded() throws {
        lock.lock()
        if sessionLoaded, session != nil { lock.unlock(); return }
        lock.unlock()

        guard let modelURL, FileManager.default.fileExists(atPath: modelURL.path) else {
            throw EmbeddingProviderError.modelUnavailable("MiniLM model not found in app bundle (expected Models/all-MiniLM-L6-v2/model_quantized.onnx)")
        }

        var err: UnsafeMutablePointer<CChar>? = nil
        let handle = modelURL.path.withCString { cstr in
            ortshim_create(cstr, &err)
        }
        if handle == nil {
            let msg = err.map { String(cString: $0) } ?? "unknown error"
            if let err { ortshim_free_string(err) }
            throw EmbeddingProviderError.modelUnavailable("ONNX Runtime session could not be created: \(msg)")
        }

        lock.lock()
        if sessionLoaded, let existing = session {
            lock.unlock()
            ortshim_destroy(handle)
            _ = existing
            return
        }
        session = handle
        sessionLoaded = true
        lock.unlock()
    }

    // MARK: - Inference

    private static func runInference(session: OpaquePointer, ids: [Int32], padID: Int32, dimension: Int) throws -> [Float] {
        guard !ids.isEmpty else {
            throw EmbeddingProviderError.inferenceFailed("Cannot embed empty token sequence")
        }
        let seqLen = ids.count
        var inputIDs = ids.map { Int64($0) }
        var attentionMask = ids.map { $0 == padID ? Int64(0) : Int64(1) }
        // Ensure CLS/SEP are attended (they are non-pad but be explicit).
        if !attentionMask.isEmpty { attentionMask[0] = 1; attentionMask[seqLen - 1] = 1 }
        var tokenTypeIDs = [Int64](repeating: 0, count: seqLen)

        var outData: UnsafeMutablePointer<Float>? = nil
        var outSeq: Int = 0
        var outHidden: Int = 0
        var err: UnsafeMutablePointer<CChar>? = nil

        let rc: Int32 = inputIDs.withUnsafeMutableBufferPointer { idsBuf in
            attentionMask.withUnsafeMutableBufferPointer { maskBuf in
                tokenTypeIDs.withUnsafeMutableBufferPointer { typeBuf in
                    ortshim_run(session,
                                idsBuf.baseAddress,
                                maskBuf.baseAddress,
                                typeBuf.baseAddress,
                                seqLen,
                                &outData,
                                &outSeq,
                                &outHidden,
                                &err)
                }
            }
        }

        if rc != 0 {
            let msg = err.map { String(cString: $0) } ?? "unknown ORT error"
            if let err { ortshim_free_string(err) }
            if let outData { ortshim_free_floats(outData) }
            throw EmbeddingProviderError.inferenceFailed(msg)
        }
        defer {
            if let err { ortshim_free_string(err) }
            if let outData { ortshim_free_floats(outData) }
        }

        guard let outData else {
            throw EmbeddingProviderError.inferenceFailed("ORT returned null output")
        }
        guard outSeq == seqLen else {
            throw EmbeddingProviderError.inferenceFailed("ORT output seq len \(outSeq) != input seq len \(seqLen)")
        }
        guard outHidden == dimension else {
            throw EmbeddingProviderError.dimensionMismatch(expected: dimension, got: outHidden)
        }

        // Mean-pool last_hidden_state [1, seq, hidden] using attention mask.
        let total = outSeq * outHidden
        let flat = Array(UnsafeBufferPointer(start: outData, count: total))
        var pooled = [Float](repeating: 0, count: outHidden)
        var maskSum: Float = 0
        for i in 0..<outSeq {
            let m = Float(attentionMask[i])
            if m == 0 { continue }
            maskSum += m
            let base = i * outHidden
            for j in 0..<outHidden {
                pooled[j] += flat[base + j] * m
            }
        }
        guard maskSum > 0 else {
            throw EmbeddingProviderError.inferenceFailed("Attention mask sum is zero")
        }
        for j in 0..<outHidden { pooled[j] /= maskSum }

        let normalized = l2Normalize(pooled)
        guard normalized.count == dimension else {
            throw EmbeddingProviderError.dimensionMismatch(expected: dimension, got: normalized.count)
        }
        return normalized
    }

    // MARK: - Tokenizer (WordPiece, MiniLM/BERT compatible)

    static func loadVocab(url: URL) throws -> [String: Int32] {
        let content = try String(contentsOf: url, encoding: .utf8)
        var map: [String: Int32] = [:]
        map.reserveCapacity(30522)
        var id: Int32 = 0
        content.enumerateLines { line, _ in
            let token = line.trimmingCharacters(in: .newlines)
            if !token.isEmpty {
                map[token] = id
                id += 1
            }
        }
        if map.isEmpty { throw EmbeddingProviderError.modelUnavailable("vocab.txt is empty") }
        return map
    }

    static func tokenize(text: String, vocab: [String: Int32], unkID: Int32, clsID: Int32, sepID: Int32, maxTokens: Int) -> [Int32] {
        var ids: [Int32] = [clsID]
        let basic = basicTokens(text)
        for token in basic {
            if ids.count >= maxTokens - 1 { break }
            for piece in wordPiece(token: token, vocab: vocab, unkID: unkID) {
                if ids.count >= maxTokens - 1 { break }
                ids.append(piece)
            }
        }
        ids.append(sepID)
        if ids.count > maxTokens { ids = Array(ids.prefix(maxTokens - 1)) + [sepID] }
        return ids
    }

    static func basicTokens(_ text: String) -> [String] {
        let lowered = text.lowercased()
        var tokens: [String] = []
        var current = ""
        current.reserveCapacity(16)
        for scalar in lowered.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !current.isEmpty { tokens.append(current); current.removeAll(keepingCapacity: true) }
                continue
            }
            if isPunctuation(scalar) {
                if !current.isEmpty { tokens.append(current); current.removeAll(keepingCapacity: true) }
                tokens.append(String(scalar))
                continue
            }
            current.unicodeScalars.append(scalar)
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    static func isPunctuation(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if (33...47).contains(v) || (58...64).contains(v) || (91...96).contains(v) || (123...126).contains(v) { return true }
        return CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar)
    }

    static func wordPiece(token: String, vocab: [String: Int32], unkID: Int32) -> [Int32] {
        if token.isEmpty { return [] }
        let chars = Array(token)
        if chars.count > 100 { return [unkID] }
        var pieces: [Int32] = []
        var start = 0
        while start < chars.count {
            var end = chars.count
            var found: Int32?
            while start < end {
                let substr = String(chars[start..<end])
                let candidate = start == 0 ? substr : "##" + substr
                if let id = vocab[candidate] {
                    found = id
                    break
                }
                end -= 1
            }
            guard let found else { return [unkID] }
            pieces.append(found)
            start = end
        }
        return pieces
    }

    static func l2Normalize(_ vector: [Float]) -> [Float] {
        var sum: Float = 0
        for v in vector { sum += v * v }
        let norm = sqrt(sum)
        guard norm > 0 else { return vector }
        return vector.map { $0 / norm }
    }
}
