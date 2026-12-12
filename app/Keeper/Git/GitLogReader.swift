import Foundation

struct GitCommandResult: Equatable, Sendable {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data
    let timedOut: Bool
}

protocol GitCommandRunning: Sendable {
    func run(executable: String, arguments: [String], currentDirectory: String?, timeoutSeconds: TimeInterval, maxOutputBytes: Int) -> GitCommandResult
}

struct ProcessGitCommandRunner: GitCommandRunning, @unchecked Sendable {
    func run(executable: String, arguments: [String], currentDirectory: String?, timeoutSeconds: TimeInterval, maxOutputBytes: Int) -> GitCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: currentDirectory)
        }
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        var stdoutData = Data()
        var stderrData = Data()
        let lock = NSLock()
        let stdoutHandle = stdoutPipe.fileHandleForReading
        let stderrHandle = stderrPipe.fileHandleForReading

        stdoutHandle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return }
            lock.lock()
            if stdoutData.count < maxOutputBytes {
                let remaining = maxOutputBytes - stdoutData.count
                stdoutData.append(data.prefix(remaining))
            }
            lock.unlock()
        }
        stderrHandle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return }
            lock.lock()
            if stderrData.count < maxOutputBytes {
                let remaining = maxOutputBytes - stderrData.count
                stderrData.append(data.prefix(remaining))
            }
            lock.unlock()
        }

        do {
            try process.run()
        } catch {
            stdoutHandle.readabilityHandler = nil
            stderrHandle.readabilityHandler = nil
            return GitCommandResult(exitCode: 127, stdout: Data(), stderr: Data((String(describing: error)).utf8), timedOut: false)
        }

        let deadline = Date().addingTimeInterval(max(0.1, timeoutSeconds))
        var timedOut = false
        while process.isRunning {
            if Date() >= deadline {
                timedOut = true
                process.terminate()
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()

        stdoutHandle.readabilityHandler = nil
        stderrHandle.readabilityHandler = nil
        // Drain remaining (bounded).
        lock.lock()
        if stdoutData.count < maxOutputBytes {
            let rest = (try? stdoutHandle.readToEnd()) ?? Data()
            let remaining = maxOutputBytes - stdoutData.count
            if remaining > 0 { stdoutData.append(rest.prefix(remaining)) }
        }
        if stderrData.count < maxOutputBytes {
            let rest = (try? stderrHandle.readToEnd()) ?? Data()
            let remaining = maxOutputBytes - stderrData.count
            if remaining > 0 { stderrData.append(rest.prefix(remaining)) }
        }
        let out = stdoutData
        let err = stderrData
        lock.unlock()

        return GitCommandResult(exitCode: process.terminationStatus, stdout: out, stderr: err, timedOut: timedOut)
    }
}

final class GitLogReader: @unchecked Sendable {
    private let runner: any GitCommandRunning
    private let executable: String
    private let timeoutSeconds: TimeInterval
    private let maxOutputBytes: Int
    private let maxCommits: Int

    init(runner: any GitCommandRunning = ProcessGitCommandRunner(),
         executable: String = "/usr/bin/env",
         timeoutSeconds: TimeInterval = 10,
         maxOutputBytes: Int = 2_000_000,
         maxCommits: Int = 200) {
        self.runner = runner
        self.executable = executable
        self.timeoutSeconds = timeoutSeconds
        self.maxOutputBytes = maxOutputBytes
        self.maxCommits = max(1, maxCommits)
    }

    func scan(repoPath: String) -> GitScanResult {
        let normalizedRepo = PermissionPreferences.normalize(path: repoPath)
        // Verify git is available / repo is valid.
        let inside = runGit(args: ["-C", normalizedRepo, "rev-parse", "--is-inside-work-tree"])
        if inside.timedOut {
            return GitScanResult(repoPath: normalizedRepo, headBranch: nil, headHash: nil, status: .failed, commits: [], errorMessage: "timeout")
        }
        if inside.exitCode == 127 {
            return GitScanResult(repoPath: normalizedRepo, headBranch: nil, headHash: nil, status: .gitUnavailable, commits: [], errorMessage: "git unavailable")
        }
        let insideOut = String(data: inside.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if inside.exitCode != 0 || insideOut != "true" {
            let err = String(data: inside.stderr, encoding: .utf8)?.lowercased() ?? ""
            if err.contains("not a git repository") {
                return GitScanResult(repoPath: normalizedRepo, headBranch: nil, headHash: nil, status: .notARepo, commits: [], errorMessage: nil)
            }
            if err.contains("command not found") || err.contains("no such file") {
                return GitScanResult(repoPath: normalizedRepo, headBranch: nil, headHash: nil, status: .gitUnavailable, commits: [], errorMessage: "git unavailable")
            }
            return GitScanResult(repoPath: normalizedRepo, headBranch: nil, headHash: nil, status: .failed, commits: [], errorMessage: "rev-parse failed")
        }

        let branchResult = runGit(args: ["-C", normalizedRepo, "rev-parse", "--abbrev-ref", "HEAD"])
        let headBranch = parseSingleLine(branchResult.stdout)

        let headHashResult = runGit(args: ["-C", normalizedRepo, "rev-parse", "--verify", "HEAD"])
        if headHashResult.exitCode != 0 {
            let err = String(data: headHashResult.stderr, encoding: .utf8)?.lowercased() ?? ""
            if err.contains("needed a single revision") || err.contains("unknown revision") || err.contains("does not have any commits") || err.contains("ambiguous argument 'head'") {
                return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: nil, status: .noCommits, commits: [], errorMessage: nil)
            }
            return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: nil, status: .failed, commits: [], errorMessage: "head unavailable")
        }
        let headHash = parseSingleLine(headHashResult.stdout)

        // Metadata only: no -p/--patch/-U/--cc/git show. --numstat gives counts only.
        let logArgs = [
            "-C", normalizedRepo,
            "log",
            "--max-count=\(maxCommits)",
            "--date=iso-strict",
            "--pretty=format:%x1e%H%x1f%h%x1f%an%x1f%aI%x1f%s",
            "--numstat"
        ]
        // Hard guard: never allow patch flags.
        let forbidden = ["-p", "--patch", "-U", "--unified", "--cc", "show"]
        if logArgs.contains(where: { forbidden.contains($0) }) {
            return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .failed, commits: [], errorMessage: "forbidden git arg")
        }

        let logResult = runGit(args: logArgs)
        if logResult.timedOut {
            return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .failed, commits: [], errorMessage: "timeout")
        }
        if logResult.exitCode != 0 {
            let err = String(data: logResult.stderr, encoding: .utf8)?.lowercased() ?? ""
            if err.contains("does not have any commits yet") {
                return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .noCommits, commits: [], errorMessage: nil)
            }
            return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .failed, commits: [], errorMessage: "git log failed")
        }

        let commits = Self.parseLogOutput(logResult.stdout, repoPath: normalizedRepo, headBranch: headBranch, maxCommits: maxCommits)
        if commits.isEmpty {
            // No commits parsed but command succeeded; treat as no commits.
            return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .noCommits, commits: [], errorMessage: nil)
        }
        return GitScanResult(repoPath: normalizedRepo, headBranch: headBranch, headHash: headHash, status: .ok, commits: commits, errorMessage: nil)
    }

    func headHash(repoPath: String) -> String? {
        let normalizedRepo = PermissionPreferences.normalize(path: repoPath)
        let result = runGit(args: ["-C", normalizedRepo, "rev-parse", "--verify", "HEAD"])
        guard result.exitCode == 0, !result.timedOut else { return nil }
        return parseSingleLine(result.stdout)
    }

    private func runGit(args: [String]) -> GitCommandResult {
        // Use /usr/bin/env to locate git; arguments are passed as array (no shell).
        return runner.run(executable: executable, arguments: ["git"] + args, currentDirectory: nil, timeoutSeconds: timeoutSeconds, maxOutputBytes: maxOutputBytes)
    }

    private func parseSingleLine(_ data: Data) -> String? {
        guard let s = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func parseLogOutput(_ data: Data, repoPath: String, headBranch: String?, maxCommits: Int) -> [GitCommitRecord] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return [] }
        // Split on record separator. First piece may be empty.
        let parts = text.components(separatedBy: "\u{1e}")
        var commits: [GitCommitRecord] = []
        commits.reserveCapacity(min(parts.count, maxCommits))

        for part in parts {
            if commits.count >= maxCommits { break }
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            // First line: hash<US>short<US>author<US>date<US>subject
            let lines = part.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard let headerLine = lines.first else { continue }
            let header = String(headerLine).trimmingCharacters(in: .whitespacesAndNewlines)
            let fields = header.components(separatedBy: "\u{1f}")
            guard fields.count >= 5 else { continue }
            let hash = fields[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let short = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let author = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let dateStr = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
            let subject = fields.dropFirst(4).joined(separator: "\u{1f}").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hash.isEmpty, !short.isEmpty else { continue }

            let authorDate = parseISODate(dateStr) ?? Date(timeIntervalSince1970: 0)

            var files: [GitCommitFileChange] = []
            var totalAdd = 0
            var totalDel = 0
            var hasAdd = false
            var hasDel = false
            if lines.count > 1 {
                for line in lines.dropFirst() {
                    let raw = String(line)
                    if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                    // numstat: <add>\t<del>\t<path> (or binary - -)
                    let cols = raw.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    guard cols.count >= 3 else { continue }
                    let addStr = cols[0].trimmingCharacters(in: .whitespaces)
                    let delStr = cols[1].trimmingCharacters(in: .whitespaces)
                    let pathField = cols.dropFirst(2).joined(separator: "\t").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !pathField.isEmpty else { continue }
                    let (filePath, renameStatus) = normalizeNumstatPath(pathField)
                    let additions: Int?
                    let deletions: Int?
                    let changeStatus: String?
                    if addStr == "-" || delStr == "-" {
                        additions = nil
                        deletions = nil
                        changeStatus = "binary"
                    } else {
                        if let a = Int(addStr) { additions = a; totalAdd += a; hasAdd = true } else { additions = nil }
                        if let d = Int(delStr) { deletions = d; totalDel += d; hasDel = true } else { deletions = nil }
                        changeStatus = renameStatus
                    }
                    files.append(GitCommitFileChange(filePath: filePath, additions: additions, deletions: deletions, changeStatus: changeStatus))
                }
            }

            commits.append(GitCommitRecord(
                repoPath: repoPath,
                commitHash: hash,
                shortHash: short,
                authorName: author.isEmpty ? "Unknown" : author,
                authorDate: authorDate,
                messageSubject: subject.isEmpty ? "(no subject)" : subject,
                headBranch: headBranch,
                filesChanged: files.count,
                additions: hasAdd ? totalAdd : nil,
                deletions: hasDel ? totalDel : nil,
                files: files
            ))
        }
        return commits
    }

    private static func parseISODate(_ value: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        if let d = f.date(from: value) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: value)
    }

    static func normalizeNumstatPath(_ raw: String) -> (path: String, status: String?) {
        // Rename forms: "old => new" or "{old => new}/suffix" or "prefix/{old => new}"
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("=>") {
            // Try brace form: prefix{old => new}suffix
            if let braceStart = trimmed.firstIndex(of: "{"), let braceEnd = trimmed.firstIndex(of: "}") , braceStart < braceEnd {
                let prefix = String(trimmed[..<braceStart])
                let suffix = String(trimmed[trimmed.index(after: braceEnd)...])
                let inner = String(trimmed[trimmed.index(after: braceStart)..<braceEnd])
                let parts = inner.components(separatedBy: " => ")
                if parts.count == 2 {
                    let newPath = prefix + parts[1] + suffix
                    return (newPath, "R")
                }
            }
            // Simple "old => new"
            let parts = trimmed.components(separatedBy: " => ")
            if parts.count == 2 {
                return (parts[1].trimmingCharacters(in: .whitespacesAndNewlines), "R")
            }
        }
        return (trimmed, nil)
    }
}
