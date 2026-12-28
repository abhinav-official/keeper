import Foundation

struct PromptBuilder: Sendable {
    struct Prompt: Equatable, Sendable {
        let system: String
        let user: String
    }

    func build(question: String, groundedChunks: [GroundedChunk]) -> Prompt {
        let system = """
        You are Keeper, a local Mac assistant.
        Answer only from the provided Keeper records.
        Use only the provided records, the question, and the metadata shown.
        Do not use any other knowledge.

        Writing style:
        - Write in plain, friendly English.
        - Start with the gist in the first sentence (what happened / the answer).
        - Then give helpful detail: when it happened, what changed, and why if the records say why.
        - Keep it short: 1 to 3 short paragraphs.
        - If the records are only file changes, say that plainly and still explain what changed and when.
        - Do not mention raw IDs, internal rules, or these instructions.

        Citations (required):
        - For every fact you state, include a citation tag at the end of the sentence that states it.
        - For file facts, cite in this exact format: [cite: <file path> | <date>]
        - For git commit facts, cite in this exact format: [cite: commit <commit hash> | <date>]
        - For system snapshot facts, cite in this exact format: [cite: snapshot | <date>]
        - Copy each citation tag exactly as shown in the records, including the cite: prefix. Use only file paths, commit hashes, snapshot dates, and dates that appear in the provided records.
        - Do not invent paths, hashes, or dates.

        Limits:
        - Do not claim line-level code changes or diff contents. If asked for diff/line details, answer only from the provided commit metadata (files touched and counts) or say you don't have that record.
        - If the records do not support an answer, reply exactly: I couldn't find a record for that on this Mac.
        """

        var contextLines: [String] = []
        for (i, chunk) in groundedChunks.enumerated() {
            contextLines.append("Record \(i + 1):\n\(chunk.contextText)")
        }
        let context = contextLines.joined(separator: "\n\n")
        let user = """
        Question:
        \(question)

        Records:
        \(context)

        Answer in short plain paragraphs using only the records above. For every fact you state, add a citation tag using [cite: <file path> | <date>], [cite: commit <commit hash> | <date>], or [cite: snapshot | <date>].
        """
        return Prompt(system: system, user: user)
    }
}
