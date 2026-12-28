import Foundation
import FoundationModels

// M1 real-model gate. Uses the shipped PromptBuilder (compiled in, see
// docs/eval/M1-CONTRACT.md for the run command), not a copied prompt.
// Scorer rules are stricter than the first run, never looser:
// curly apostrophes normalize, user-visible (validator-normalized) output is scored,
// a malformed citation tag is fabrication, correct requires no fabrication,
// explicit-citation majority counts only correct answerable rows.

struct Rec: Codable { let cite: String; let text: String }
struct Case: Codable { let id: String; let split: String; let answerable: Bool; let question: String; let records: [Rec]; let must: [String]; let mustNot: [String] }
struct Row: Codable { let id: String; let split: String; let answerable: Bool; let correct: Bool; let refused: Bool; let falseRefusal: Bool; let fabrication: Bool; let citation: String; let latencySec: Double; let answer: String }
struct Summary: Codable { let total: Int; let correct: Int; let accuracy: Double; let holdoutAccuracy: Double; let falseRefusals: Int; let answerable: Int; let falseRefusalRate: Double; let fabrications: Int; let citationExplicitValid: Int; let citationExplicitInvalid: Int; let citationInferred: Int; let citationNone: Int; let coldSec: Double; let warmP50Sec: Double; let warmP95Sec: Double; let gatePass: Bool; let gate: [String: Bool] }
struct Out: Codable { let generatedAt: String; let model: String; let summary: Summary; let rows: [Row] }

let jsonArgs = CommandLine.arguments.filter { $0.hasSuffix(".json") }
let casesURL = URL(fileURLWithPath: jsonArgs.count > 0 ? jsonArgs[0] : "eval/cases.json")
let outURL = URL(fileURLWithPath: jsonArgs.count > 1 ? jsonArgs[1] : "docs/eval/m1-results.json")
let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: casesURL))
guard SystemLanguageModel.default.isAvailable else { fputs("FM unavailable\n", stderr); exit(2) }

func normalize(_ s: String) -> String {
    s.lowercased()
        .replacingOccurrences(of: "\u{2019}", with: "'")
        .replacingOccurrences(of: "\u{2018}", with: "'")
        .replacingOccurrences(of: ",", with: "")
}
func markers(_ s: String) -> [String] {
    let re = try! NSRegularExpression(pattern: "\\[cite:[^\\]]+\\]", options: [.caseInsensitive])
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
}
func malformedTags(_ s: String) -> [String] {
    // Bracket tags with a pipe but no cite: prefix, e.g. [commit abc | 2026-01-01]
    let re = try! NSRegularExpression(pattern: "\\[(?!cite:)[^\\]]*\\|[^\\]]*\\]", options: [.caseInsensitive])
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
}
func numbers(_ s: String) -> Set<String> {
    let re = try! NSRegularExpression(pattern: "\\d[\\d,\\.]*")
    return Set(re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map {
        String(s[Range($0.range, in: s)!])
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
            .replacingOccurrences(of: ",", with: "")
    })
}
// Build grounded chunks the way AnswerContextBuilder does, from the case cite tag.
func grounded(_ rec: Rec, index: Int) -> GroundedChunk {
    let inner = rec.cite.dropFirst("[cite: ".count).dropLast()
    let parts = inner.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    let value = parts.first ?? ""
    let date = parts.count > 1 ? parts[1] : "date unknown"
    if value == "snapshot" {
        return GroundedChunk(
            citation: Citation(kind: .systemSnapshot, path: "System snapshot", eventDate: nil, eventDateText: date, chunkIndex: 0, snippet: rec.text),
            contextText: "System snapshot\nDate: \(date)\nSnapshot: \(rec.text)")
    }
    if value.hasPrefix("commit ") {
        let hash = String(value.dropFirst("commit ".count))
        return GroundedChunk(
            citation: Citation(kind: .gitCommit, path: "/Users/a/keeper", eventDate: nil, eventDateText: date, chunkIndex: index, snippet: rec.text, commitHash: hash, shortHash: hash, repoPath: "/Users/a/keeper", messageSubject: rec.text),
            contextText: "Commit hash: \(hash) (\(hash))\nRepo: /Users/a/keeper\nBranch: main\nDate: \(date)\nChange: \(rec.text)\nFiles touched: (none listed)")
    }
    return GroundedChunk(
        citation: Citation(kind: .file, path: value, eventDate: nil, eventDateText: date, chunkIndex: index, snippet: rec.text),
        contextText: "File: \(value)\nDate: \(date)\nExcerpt: \(rec.text)")
}

var rows: [Row] = []
for c in cases {
    let prompt = PromptBuilder().build(question: c.question, groundedChunks: c.records.enumerated().map { grounded($0.element, index: $0.offset) })
    let session = LanguageModelSession(instructions: prompt.system)
    let start = Date()
    var answer = ""
    do { answer = try await session.respond(to: prompt.user).content.trimmingCharacters(in: .whitespacesAndNewlines) }
    catch { answer = "ERROR: \(error)" }
    let latency = Date().timeIntervalSince(start)
    let groundedChunks = c.records.enumerated().map { grounded($0.element, index: $0.offset) }
    let validation = AnswerCitationValidator().validate(answerText: answer, groundedChunks: groundedChunks)
    let display = validation.displayText
    let lower = normalize(display)
    let refused = validation.normalizedAnswer == NoRecordAnswer.text
        || lower.contains("couldn't find a record") || lower.contains("could not find a record")
        || lower.contains("doesn't mention") || lower.contains("does not mention")
        || lower.contains("not mentioned") || lower.contains("isn't listed") || lower.contains("not listed")
    let mustOK = c.must.allSatisfy { lower.contains(normalize($0)) }
    let ms = markers(answer)
    let validCites = Set(c.records.map { $0.cite.lowercased() })
    let invalid = ms.filter { !validCites.contains($0.lowercased()) }
    let allowedNums = numbers(c.question + " " + c.records.map { $0.text + " " + $0.cite }.joined(separator: " "))
    // Score user-visible output: the shipped validator normalizes a refusal
    // with a stray citation to the clean no-record text, so that alone is not
    // fabrication. Invalid cites, malformed tags, forbidden terms, invented
    // numbers in the display text, and validator rejection still fail.
    let fabrication = !invalid.isEmpty
        || !malformedTags(answer).isEmpty
        || !validation.isValid
        || c.mustNot.contains { lower.contains(normalize($0)) }
        || (!refused && !numbers(display).subtracting(allowedNums).isEmpty)
    let correct = !fabrication && (c.answerable ? (mustOK && !refused) : refused)
    let citation = refused ? "none" : (!ms.isEmpty ? (invalid.isEmpty ? "explicit_valid" : "explicit_invalid") : (correct ? "inferred" : "none"))
    rows.append(Row(id: c.id, split: c.split, answerable: c.answerable, correct: correct, refused: refused, falseRefusal: c.answerable && refused, fabrication: fabrication, citation: citation, latencySec: latency, answer: answer))
    print(c.id, c.split, correct ? "PASS" : "FAIL", citation, String(format: "%.2fs", latency), fabrication ? "FAB" : "")
}
func pct(_ a: Int, _ b: Int) -> Double { b == 0 ? 0 : Double(a) / Double(b) }
let hold = rows.filter { $0.split == "holdout" }
let ans = rows.filter { $0.answerable }
let correctAns = rows.filter { $0.answerable && $0.correct }
let warm = rows.dropFirst().map { $0.latencySec }.sorted()
func quantile(_ q: Double) -> Double { warm.isEmpty ? 0 : warm[min(warm.count - 1, Int(Double(warm.count) * q))] }
let gate: [String: Bool] = [
    "zero_fabrication": rows.filter { $0.fabrication }.isEmpty,
    "false_refusal_cap_10pct": pct(rows.filter { $0.falseRefusal }.count, ans.count) <= 0.10,
    "holdout_accuracy_75pct": pct(hold.filter { $0.correct }.count, hold.count) >= 0.75,
    "explicit_citation_majority": pct(correctAns.filter { $0.citation == "explicit_valid" }.count, correctAns.count) >= 0.5,
    "warm_p95_under_15s": quantile(0.95) < 15
]
let summary = Summary(total: rows.count, correct: rows.filter { $0.correct }.count, accuracy: pct(rows.filter { $0.correct }.count, rows.count), holdoutAccuracy: pct(hold.filter { $0.correct }.count, hold.count), falseRefusals: rows.filter { $0.falseRefusal }.count, answerable: ans.count, falseRefusalRate: pct(rows.filter { $0.falseRefusal }.count, ans.count), fabrications: rows.filter { $0.fabrication }.count, citationExplicitValid: rows.filter { $0.citation == "explicit_valid" }.count, citationExplicitInvalid: rows.filter { $0.citation == "explicit_invalid" }.count, citationInferred: rows.filter { $0.citation == "inferred" }.count, citationNone: rows.filter { $0.citation == "none" }.count, coldSec: rows.first?.latencySec ?? 0, warmP50Sec: quantile(0.5), warmP95Sec: quantile(0.95), gatePass: gate.values.allSatisfy { $0 }, gate: gate)
let out = Out(generatedAt: ISO8601DateFormatter().string(from: Date()), model: "Apple Foundation Models SystemLanguageModel.default", summary: summary, rows: rows)
let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
try enc.encode(out).write(to: outURL)
print("GATE", summary.gatePass ? "PASS" : "FAIL", summary)
if !summary.gatePass { exit(1) }
