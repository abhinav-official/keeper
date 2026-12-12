import XCTest
@testable import Keeper

final class GitLogReaderTests: XCTestCase {

    final class FakeRunner: GitCommandRunning, @unchecked Sendable {
        struct Call: Equatable { let executable: String; let arguments: [String] }
        var calls: [Call] = []
        var responses: [String: GitCommandResult] = [:] // key = joined args

        func run(executable: String, arguments: [String], currentDirectory: String?, timeoutSeconds: TimeInterval, maxOutputBytes: Int) -> GitCommandResult {
            calls.append(Call(executable: executable, arguments: arguments))
            let key = arguments.joined(separator: " ")
            if let r = responses[key] { return r }
            // prefix match
            if let match = responses.first(where: { key.contains($0.key) }) { return match.value }
            return GitCommandResult(exitCode: 1, stdout: Data(), stderr: Data("missing fake".utf8), timedOut: false)
        }
    }

    func testParsesLogAndNumstatWithoutPatchFlags() throws {
        let runner = FakeRunner()
        let repo = "/tmp/repo"
        runner.responses["-C /tmp/repo rev-parse --is-inside-work-tree"] = GitCommandResult(exitCode: 0, stdout: Data("true\n".utf8), stderr: Data(), timedOut: false)
        runner.responses["-C /tmp/repo rev-parse --abbrev-ref HEAD"] = GitCommandResult(exitCode: 0, stdout: Data("main\n".utf8), stderr: Data(), timedOut: false)
        runner.responses["-C /tmp/repo rev-parse --verify HEAD"] = GitCommandResult(exitCode: 0, stdout: Data("abc123abc123abc123abc123abc123abc123abcd\n".utf8), stderr: Data(), timedOut: false)
        let log = "\u{1e}abc123abc123abc123abc123abc123abc123abcd\u{1f}abc123a\u{1f}Alice\u{1f}2026-12-10T10:00:00Z\u{1f}Add feature\n12\t3\tSources/App.swift\n-\t-\timage.png\n"
        runner.responses["--numstat"] = GitCommandResult(exitCode: 0, stdout: Data(log.utf8), stderr: Data(), timedOut: false)

        let reader = GitLogReader(runner: runner, maxCommits: 200)
        let result = reader.scan(repoPath: repo)

        XCTAssertEqual(result.status, .ok)
        XCTAssertEqual(result.headBranch, "main")
        XCTAssertEqual(result.commits.count, 1)
        let commit = try XCTUnwrap(result.commits.first)
        XCTAssertEqual(commit.commitHash, "abc123abc123abc123abc123abc123abc123abcd")
        XCTAssertEqual(commit.shortHash, "abc123a")
        XCTAssertEqual(commit.authorName, "Alice")
        XCTAssertEqual(commit.messageSubject, "Add feature")
        XCTAssertEqual(commit.headBranch, "main")
        XCTAssertEqual(commit.filesChanged, 2)
        XCTAssertEqual(commit.additions, 12)
        XCTAssertEqual(commit.deletions, 3)
        XCTAssertEqual(commit.files[0].filePath, "Sources/App.swift")
        XCTAssertEqual(commit.files[0].additions, 12)
        XCTAssertEqual(commit.files[0].deletions, 3)
        XCTAssertNil(commit.files[1].additions)
        XCTAssertEqual(commit.files[1].changeStatus, "binary")

        // Hard rule: never use patch flags.
        let allArgs = runner.calls.map { $0.arguments.joined(separator: " ") }.joined(separator: "\n")
        XCTAssertFalse(allArgs.contains("--patch"))
        XCTAssertFalse(allArgs.contains(" -p "))
        XCTAssertFalse(allArgs.contains("-U"))
        XCTAssertFalse(allArgs.contains("--cc"))
        XCTAssertFalse(allArgs.contains(" show "))
    }

    func testNoCommitsMapsToNoCommitsStatus() {
        let runner = FakeRunner()
        let repo = "/tmp/emptyrepo"
        runner.responses["--is-inside-work-tree"] = GitCommandResult(exitCode: 0, stdout: Data("true\n".utf8), stderr: Data(), timedOut: false)
        runner.responses["--abbrev-ref"] = GitCommandResult(exitCode: 0, stdout: Data("main\n".utf8), stderr: Data(), timedOut: false)
        runner.responses["--verify HEAD"] = GitCommandResult(exitCode: 128, stdout: Data(), stderr: Data("fatal: Needed a single revision\n".utf8), timedOut: false)

        let reader = GitLogReader(runner: runner)
        let result = reader.scan(repoPath: repo)
        XCTAssertEqual(result.status, .noCommits)
        XCTAssertTrue(result.commits.isEmpty)
    }

    func testGitUnavailable() {
        let runner = FakeRunner()
        let repo = "/tmp/repo"
        runner.responses["--is-inside-work-tree"] = GitCommandResult(exitCode: 127, stdout: Data(), stderr: Data("command not found".utf8), timedOut: false)
        let reader = GitLogReader(runner: runner)
        let result = reader.scan(repoPath: repo)
        XCTAssertEqual(result.status, .gitUnavailable)
    }

    func testParseRenameNumstatPath() {
        let (path, status) = GitLogReader.normalizeNumstatPath("old name.swift => new name.swift")
        XCTAssertEqual(path, "new name.swift")
        XCTAssertEqual(status, "R")
    }
}
