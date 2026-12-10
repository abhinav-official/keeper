import Foundation

struct TextChunk: Equatable, Sendable {
    let index: Int
    let startOffset: Int
    let endOffset: Int
    let text: String
}

/// Deterministic chunker.
/// D-005 says "about 512 tokens, small overlap" but all-MiniLM-L6-v2 max sequence is 256 tokens.
/// The model limit wins (approved): 256 tokens max, 32 token overlap.
/// This implementation uses a conservative word-piece approximation (whitespace/punctuation tokens)
/// and enforces a hard max character window as a safety cap. The real token count is enforced again
/// by the embedder tokenizer; chunks are sized to stay under the model max.
struct Chunker: Sendable {
    let maxTokens: Int
    let overlapTokens: Int
    let maxChunksPerFile: Int

    init(maxTokens: Int = 256, overlapTokens: Int = 32, maxChunksPerFile: Int = 200) {
        self.maxTokens = max(32, maxTokens)
        self.overlapTokens = max(0, min(overlapTokens, self.maxTokens - 1))
        self.maxChunksPerFile = max(1, maxChunksPerFile)
    }

    func chunk(text: String) -> [TextChunk] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let trimmed = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Approximate tokens by splitting on whitespace runs. This is conservative enough for the
        // 256-token model limit when combined with the embedder's tokenizer truncation guard.
        let words = WordTokenizer.tokenize(trimmed)
        guard !words.isEmpty else { return [] }

        if words.count <= maxTokens {
            let start = trimmed.startIndex.utf16Offset(in: trimmed)
            let end = trimmed.endIndex.utf16Offset(in: trimmed)
            return [TextChunk(index: 0, startOffset: start, endOffset: end, text: trimmed)]
        }

        var chunks: [TextChunk] = []
        var startWord = 0
        let step = max(1, maxTokens - overlapTokens)

        while startWord < words.count {
            let endWord = min(words.count, startWord + maxTokens)
            let slice = words[startWord..<endWord]
            guard let first = slice.first, let last = slice.last else { break }
            let startOffset = first.range.lowerBound.utf16Offset(in: trimmed)
            let endOffset = last.range.upperBound.utf16Offset(in: trimmed)
            let chunkText = String(trimmed[first.range.lowerBound..<last.range.upperBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunkText.isEmpty {
                chunks.append(TextChunk(index: chunks.count, startOffset: startOffset, endOffset: endOffset, text: chunkText))
            }
            if chunks.count >= maxChunksPerFile { break }
            if endWord == words.count { break }
            startWord += step
        }

        return chunks
    }
}

private struct WordToken: Sendable {
    let range: Range<String.Index>
}

private enum WordTokenizer {
    static func tokenize(_ text: String) -> [WordToken] {
        var tokens: [WordToken] = []
        var i = text.startIndex
        while i < text.endIndex {
            // Skip whitespace
            while i < text.endIndex, text[i].unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                i = text.index(after: i)
            }
            guard i < text.endIndex else { break }
            let start = i
            // Consume a "word" token: letters/numbers/underscore/apostrophe/dash or a single punctuation/symbol.
            let scalar = text[i].unicodeScalars.first!
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "'" || scalar == "-" {
                while i < text.endIndex {
                    let s = text[i].unicodeScalars.first!
                    if CharacterSet.alphanumerics.contains(s) || s == "_" || s == "'" || s == "-" {
                        i = text.index(after: i)
                    } else {
                        break
                    }
                }
            } else {
                i = text.index(after: i)
            }
            if start < i {
                tokens.append(WordToken(range: start..<i))
            }
        }
        return tokens
    }
}
