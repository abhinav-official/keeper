import Foundation
import FoundationModels

struct Rec: Codable { let cite: String; let text: String }
struct Case: Codable { let id: String; let split: String; let answerable: Bool; let question: String; let records: [Rec]; let must: [String]; let mustNot: [String] }
struct Row: Codable { let id: String; let split: String; let answerable: Bool; let correct: Bool; let refused: Bool; let falseRefusal: Bool; let fabrication: Bool; let citation: String; let latencySec: Double; let answer: String }
struct Summary: Codable { let total: Int; let correct: Int; let accuracy: Double; let holdoutAccuracy: Double; let falseRefusals: Int; let answerable: Int; let falseRefusalRate: Double; let fabrications: Int; let citationExplicitValid: Int; let citationExplicitInvalid: Int; let citationInferred: Int; let citationNone: Int; let coldSec: Double; let warmP50Sec: Double; let warmP95Sec: Double; let gatePass: Bool; let gate: [String: Bool] }
struct Out: Codable { let generatedAt: String; let model: String; let summary: Summary; let rows: [Row] }

let casesURL = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "eval/cases.json")
let outURL = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "docs/eval/m1-results.json")
let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: casesURL))
guard SystemLanguageModel.default.isAvailable else { fputs("FM unavailable\n", stderr); exit(2) }
let noRecord = "I couldn't find a record for that on this Mac."
let system = """
You are Keeper, a local Mac assistant. Answer only from provided records. Do not use other knowledge.
Plain friendly English, gist first, 1 to 3 short paragraphs.
Citations required: every fact sentence ends with exact citation tag copied from a record, format [cite: <file path> | <date>] or [cite: commit <hash> | <date>] or [cite: snapshot | <date>].
Copy citation tags exactly as shown in records. Do not invent paths, hashes, dates, numbers or names.
If records do not support answer, reply exactly: \(noRecord)
"""
func markers(_ s: String) -> [String] {
    let re = try! NSRegularExpression(pattern: "\\[cite:[^\\]]+\\]", options: [.caseInsensitive])
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
}
func numbers(_ s: String) -> Set<String> {
    let re = try! NSRegularExpression(pattern: "\\d[\\d,\\.]*")
    return Set(re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]).trimmingCharacters(in: CharacterSet(charactersIn: ".,")) })
}
var rows: [Row] = []
for (i, c) in cases.enumerated() {
    let records = c.records.enumerated().map { "Record \($0.offset+1): \($0.element.text) \($0.element.cite)" }.joined(separator: "\n\n")
    let user = "Question:\n\(c.question)\n\nRecords:\n\(records)\n\nAnswer only from records, citation tag copied exactly per fact."
    let session = LanguageModelSession(instructions: system)
    let start = Date()
    var answer = ""
    do { answer = try await session.respond(to: user).content.trimmingCharacters(in: .whitespacesAndNewlines) }
    catch { answer = "ERROR: \(error)" }
    let latency = Date().timeIntervalSince(start)
    let lower = answer.lowercased()
    let refused = lower.contains("couldn't find a record") || lower.contains("could not find a record") || lower.contains("no record")
    let mustOK = c.must.allSatisfy { lower.contains($0.lowercased()) }
    let correct = c.answerable ? (mustOK && !refused) : refused
    let ms = markers(answer)
    let validCites = Set(c.records.map { $0.cite.lowercased() })
    let invalid = ms.filter { !validCites.contains($0.lowercased()) }
    let citation = refused ? "none" : (!ms.isEmpty ? (invalid.isEmpty ? "explicit_valid" : "explicit_invalid") : (correct ? "inferred" : "none"))
    let allowedNums = numbers(c.question + " " + c.records.map{$0.text + " " + $0.cite}.joined(separator: " "))
    let badNums = numbers(answer).subtracting(allowedNums)
    let fabrication = !invalid.isEmpty || c.mustNot.contains { lower.contains($0.lowercased()) } || (!refused && !badNums.isEmpty)
    rows.append(Row(id: c.id, split: c.split, answerable: c.answerable, correct: correct, refused: refused, falseRefusal: c.answerable && refused, fabrication: fabrication, citation: citation, latencySec: latency, answer: answer))
    print(c.id, c.split, correct ? "PASS" : "FAIL", citation, String(format: "%.2fs", latency), fabrication ? "FAB" : "")
    _ = i
}
func pct(_ a: Int, _ b: Int) -> Double { b == 0 ? 0 : Double(a)/Double(b) }
let hold = rows.filter{$0.split=="holdout"}
let ans = rows.filter{$0.answerable}
let warm = rows.dropFirst().map{$0.latencySec}.sorted()
func quantile(_ q: Double) -> Double { warm.isEmpty ? 0 : warm[min(warm.count-1, Int(Double(warm.count)*q))] }
let gate: [String: Bool] = [
 "zero_fabrication": rows.filter{$0.fabrication}.isEmpty,
 "false_refusal_cap_10pct": pct(rows.filter{$0.falseRefusal}.count, ans.count) <= 0.10,
 "holdout_accuracy_75pct": pct(hold.filter{$0.correct}.count, hold.count) >= 0.75,
 "explicit_citation_majority": rows.filter{$0.citation=="explicit_valid"}.count >= rows.filter{$0.answerable && $0.correct}.count/2,
 "warm_p95_under_15s": quantile(0.95) < 15
]
let summary = Summary(total: rows.count, correct: rows.filter{$0.correct}.count, accuracy: pct(rows.filter{$0.correct}.count, rows.count), holdoutAccuracy: pct(hold.filter{$0.correct}.count, hold.count), falseRefusals: rows.filter{$0.falseRefusal}.count, answerable: ans.count, falseRefusalRate: pct(rows.filter{$0.falseRefusal}.count, ans.count), fabrications: rows.filter{$0.fabrication}.count, citationExplicitValid: rows.filter{$0.citation=="explicit_valid"}.count, citationExplicitInvalid: rows.filter{$0.citation=="explicit_invalid"}.count, citationInferred: rows.filter{$0.citation=="inferred"}.count, citationNone: rows.filter{$0.citation=="none"}.count, coldSec: rows.first?.latencySec ?? 0, warmP50Sec: quantile(0.5), warmP95Sec: quantile(0.95), gatePass: gate.values.allSatisfy{$0}, gate: gate)
let out = Out(generatedAt: ISO8601DateFormatter().string(from: Date()), model: "Apple Foundation Models SystemLanguageModel.default", summary: summary, rows: rows)
let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
try enc.encode(out).write(to: outURL)
print("GATE", summary.gatePass ? "PASS" : "FAIL", summary)
