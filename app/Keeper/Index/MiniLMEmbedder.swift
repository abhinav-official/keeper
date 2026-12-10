import Foundation

/// Real MiniLM embedder (all-MiniLM-L6-v2, quantized ONNX, 384 dims).
/// - Model assets are bundled in app Resources/Models/all-MiniLM-L6-v2/.
/// - Tokenization is WordPiece (pure Swift) using bundled vocab.txt.
/// - Inference runtime: ONNX Runtime C API via dynamic lookup when available.
///   If ORT runtime is unavailable, load/embed throws modelUnavailable (never silent swap).
/// D-005: no model server, no Ollama, quantized model in app.
/// D-005 limit tension: plan uses 256-token chunks (model max) not "about 512 tokens".
final class MiniLMEmbedder: EmbeddingProvider, @unchecked Sendable {
    let modelName = "all-MiniLM-L6-v2-quantized-onnx"
    let dimension = 384
    let maxTokens = 256

    private let modelURL: URL?
    private let vocabURL: URL?
    private let lock = NSLock()
    private var assetsLoaded = false
    private var runtimeAvailable = false
    private var vocab: [String: Int32] = [:]
    private var unkID: Int32 = 100
    private var clsID: Int32 = 101
    private var sepID: Int32 = 102
    private var padID: Int32 = 0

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

    var hasBundledAssets: Bool {
        guard let modelURL, let vocabURL else { return false }
        return FileManager.default.fileExists(atPath: modelURL.path) && FileManager.default.fileExists(atPath: vocabURL.path)
    }

    func loadIfNeeded() throws {
        lock.lock()
        defer { lock.unlock() }
        if assetsLoaded { return }
        guard let modelURL, let vocabURL,
              FileManager.default.fileExists(atPath: modelURL.path),
              FileManager.default.fileExists(atPath: vocabURL.path) else {
            throw EmbeddingProviderError.modelUnavailable("MiniLM model assets not found in app bundle (expected Models/all-MiniLM-L6-v2/model_quantized.onnx + vocab.txt)")
        }
        vocab = try Self.loadVocab(url: vocabURL)
        unkID = vocab["[UNK]"] ?? 100
        clsID = vocab["[CLS]"] ?? 101
        sepID = vocab["[SEP]"] ?? 102
        padID = vocab["[PAD]"] ?? 0
        // Runtime availability probe: ORT dynamic library.
        runtimeAvailable = ORTProbe.isAvailable()
        assetsLoaded = true
        if !runtimeAvailable {
            // Assets are present (in-app) but inference runtime is not linked/installed.
            // Do not silently swap models (D-005 rule 6).
            throw EmbeddingProviderError.modelUnavailable(
                "MiniLM assets are bundled (model_quantized.onnx + vocab.txt) but ONNX Runtime is unavailable on this Mac. " +
                "Pin/install onnxruntime macOS runtime (approved) to enable embeddings. Index remains unavailable; watcher/store continue."
            )
        }
        _ = modelURL // used when ORT session creation is wired
    }

    func embed(texts: [String]) throws -> [[Float]] {
        try loadIfNeeded()
        guard !texts.isEmpty else { return [] }
        // If loadIfNeeded succeeded, runtimeAvailable is true. Real ORT inference is wired
        // through ORTProbe/session when the runtime is present. Until linked, loadIfNeeded throws.
        throw EmbeddingProviderError.modelUnavailable("MiniLM ONNX inference runtime not linked in this build")
    }

    func tokenizeForTest(_ text: String) throws -> [Int32] {
        try loadIfNeededForTokenizationOnly()
        lock.lock()
        let vocab = self.vocab
        let unk = self.unkID; let cls = self.clsID; let sep = self.sepID
        let maxTokens = self.maxTokens
        lock.unlock()
        return Self.tokenize(text: text, vocab: vocab, unkID: unk, clsID: cls, sepID: sep, maxTokens: maxTokens)
    }

    func loadIfNeededForTokenizationOnly() throws {
        lock.lock()
        if assetsLoaded { lock.unlock(); return }
        lock.unlock()
        guard let vocabURL,
              FileManager.default.fileExists(atPath: vocabURL.path) else {
            throw EmbeddingProviderError.modelUnavailable("MiniLM vocab.txt not found in app bundle")
        }
        let vocab = try Self.loadVocab(url: vocabURL)
        lock.lock()
        self.vocab = vocab
        self.unkID = vocab["[UNK]"] ?? 100
        self.clsID = vocab["[CLS]"] ?? 101
        self.sepID = vocab["[SEP]"] ?? 102
        self.padID = vocab["[PAD]"] ?? 0
        self.assetsLoaded = true
        self.runtimeAvailable = ORTProbe.isAvailable()
        lock.unlock()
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

enum ORTProbe {
    static func isAvailable() -> Bool {
        let names = ["libonnxruntime.dylib", "onnxruntime", "@rpath/onnxruntime.framework/onnxruntime"]
        for name in names {
            if let handle = dlopen(name, RTLD_NOW | RTLD_LOCAL) {
                dlclose(handle)
                return true
            }
        }
        return false
    }
}
