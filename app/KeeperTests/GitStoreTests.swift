import XCTest
@testable import Keeper

final class GitStoreTests: XCTestCase {
    func testMigrationV3CreatesGitTables() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        XCTAssertTrue(try store.tableExists("git_repos"))
        XCTAssertTrue(try store.tableExists("git_commits"))
        XCTAssertTrue(try store.tableExists("git_commit_files"))
        XCTAssertTrue(try store.tableExists("git_commits_fts"))
    }

    func testReplaceCommitsIsIdempotentAndNoDiffColumns() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }
        let git = GitStore(store: store)

        let commit = GitCommitRecord(
            repoPath: "/repo",
            commitHash: "abc1234",
            shortHash: "abc1234",
            authorName: "Alice",
            authorDate: Date(timeIntervalSince1970: 1000),
            messageSubject: "Hello",
            headBranch: "main",
            filesChanged: 1,
            additions: 2,
            deletions: 1,
            files: [GitCommitFileChange(filePath: "README.md", additions: 2, deletions: 1, changeStatus: "M")]
        )

        try git.replaceCommits(repoPath: "/repo", commits: [commit], scannedAt: Date(timeIntervalSince1970: 2000), headBranch: "main", headHash: "abc1234", status: .ok, errorMessage: nil)
        try git.replaceCommits(repoPath: "/repo", commits: [commit], scannedAt: Date(timeIntervalSince1970: 3000), headBranch: "main", headHash: "abc1234", status: .ok, errorMessage: nil)

        let commits = try git.fetchRecentCommits(limit: 10)
        XCTAssertEqual(commits.count, 1)
        XCTAssertEqual(commits.first?.commitHash, "abc1234")

        let hits = try git.searchCommits(query: "Hello", limit: 10, policy: nil)
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.shortHash, "abc1234")
        // No diff text field exists; summary is only path/count metadata.
        XCTAssertTrue(hits.first?.filesSummary.contains("README.md") == true)
        XCTAssertTrue(hits.first?.filesSummary.contains("+2") == true)
        XCTAssertFalse(hits.first?.filesSummary.contains("diff --git") == true)
    }
}
