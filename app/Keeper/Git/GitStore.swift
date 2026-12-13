import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class GitStore: @unchecked Sendable {
    private let store: SQLiteStore

    init(store: SQLiteStore) {
        self.store = store
    }

    func upsertRepo(_ repo: GitRepoRecord) throws {
        try store.withDatabase { db in
            let sql = """
            INSERT INTO git_repos(repo_path, head_branch, last_head_hash, last_scanned_at, last_status, last_error)
            VALUES(?,?,?,?,?,?)
            ON CONFLICT(repo_path) DO UPDATE SET
              head_branch=excluded.head_branch,
              last_head_hash=excluded.last_head_hash,
              last_scanned_at=excluded.last_scanned_at,
              last_status=excluded.last_status,
              last_error=excluded.last_error;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, repo.repoPath)
            bindTextOptional(stmt, 2, repo.headBranch)
            bindTextOptional(stmt, 3, repo.lastHeadHash)
            bindDoubleOptional(stmt, 4, repo.lastScannedAt?.timeIntervalSince1970)
            bindText(stmt, 5, repo.lastStatus.rawValue)
            bindTextOptional(stmt, 6, repo.lastError)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
        }
    }

    func fetchRepo(path: String) throws -> GitRepoRecord? {
        try store.withDatabase { db in
            let stmt = try prepare(db: db, sql: "SELECT repo_path, head_branch, last_head_hash, last_scanned_at, last_status, last_error FROM git_repos WHERE repo_path = ? LIMIT 1;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, path)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return GitRepoRecord(
                repoPath: columnText(stmt, 0) ?? path,
                headBranch: columnText(stmt, 1),
                lastHeadHash: columnText(stmt, 2),
                lastScannedAt: columnDoubleOptional(stmt, 3).map { Date(timeIntervalSince1970: $0) },
                lastStatus: GitRepoStatus(rawValue: columnText(stmt, 4) ?? "failed") ?? .failed,
                lastError: columnText(stmt, 5)
            )
        }
    }

    func replaceCommits(repoPath: String, commits: [GitCommitRecord], scannedAt: Date, headBranch: String?, headHash: String?, status: GitRepoStatus, errorMessage: String?) throws {
        try store.withDatabase { db in
            try exec(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                // Replace repo status row.
                try upsertRepo(db: db, repo: GitRepoRecord(repoPath: repoPath, headBranch: headBranch, lastHeadHash: headHash, lastScannedAt: scannedAt, lastStatus: status, lastError: errorMessage))

                // Delete existing commits/files/fts for this repo then insert fresh snapshot.
                // This keeps the store idempotent and bounded to latest cap.
                try deleteRepoCommits(db: db, repoPath: repoPath)

                for commit in commits {
                    try insertCommit(db: db, commit: commit, recordedAt: scannedAt)
                    try insertCommitFiles(db: db, commit: commit)
                    try insertCommitFTS(db: db, commit: commit)
                }

                try exec(db: db, sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? exec(db: db, sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func recordScanStatus(repoPath: String, headBranch: String?, headHash: String?, status: GitRepoStatus, errorMessage: String?, scannedAt: Date = Date()) throws {
        try upsertRepo(GitRepoRecord(repoPath: repoPath, headBranch: headBranch, lastHeadHash: headHash, lastScannedAt: scannedAt, lastStatus: status, lastError: errorMessage))
    }

    func fetchRecentCommits(limit: Int = 200) throws -> [GitCommitRecord] {
        try store.withDatabase { db in
            let stmt = try prepare(db: db, sql: """
            SELECT repo_path, commit_hash, short_hash, author_name, author_date, message_subject, head_branch, files_changed, additions, deletions
            FROM git_commits ORDER BY author_date DESC LIMIT ?;
            """)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))
            var out: [GitCommitRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(GitCommitRecord(
                    repoPath: columnText(stmt, 0) ?? "",
                    commitHash: columnText(stmt, 1) ?? "",
                    shortHash: columnText(stmt, 2) ?? "",
                    authorName: columnText(stmt, 3) ?? "Unknown",
                    authorDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    messageSubject: columnText(stmt, 5) ?? "",
                    headBranch: columnText(stmt, 6),
                    filesChanged: Int(sqlite3_column_int64(stmt, 7)),
                    additions: columnIntOptional(stmt, 8),
                    deletions: columnIntOptional(stmt, 9),
                    files: []
                ))
            }
            return out
        }
    }

    func fetchCommitFiles(repoPath: String, commitHash: String, limit: Int = 50) throws -> [GitCommitFileChange] {
        try store.withDatabase { db in
            let stmt = try prepare(db: db, sql: "SELECT file_path, additions, deletions, change_status FROM git_commit_files WHERE repo_path = ? AND commit_hash = ? ORDER BY file_path ASC LIMIT ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, repoPath)
            bindText(stmt, 2, commitHash)
            sqlite3_bind_int(stmt, 3, Int32(limit))
            var out: [GitCommitFileChange] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(GitCommitFileChange(filePath: columnText(stmt, 0) ?? "", additions: columnIntOptional(stmt, 1), deletions: columnIntOptional(stmt, 2), changeStatus: columnText(stmt, 3)))
            }
            return out
        }
    }

    func searchCommits(query: String, limit: Int = 10, policy: WatchPolicy? = nil) throws -> [GitCommitEvidence] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try store.withDatabase { db in
            let sql = """
            SELECT c.repo_path, c.commit_hash, c.short_hash, c.author_name, c.author_date, c.message_subject, c.head_branch,
                   c.files_changed, c.additions, c.deletions, bm25(git_commits_fts) AS rank
            FROM git_commits_fts
            JOIN git_commits c ON c.repo_path = git_commits_fts.repo_path AND c.commit_hash = git_commits_fts.commit_hash
            WHERE git_commits_fts MATCH ?
            ORDER BY rank ASC
            LIMIT ?;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, ftsQuery(from: trimmed))
            sqlite3_bind_int(stmt, 2, Int32(max(limit * 3, 20)))
            var hits: [GitCommitEvidence] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let repoPath = columnText(stmt, 0) ?? ""
                if let policy, !policy.allows(path: repoPath) { continue }
                let bm25 = sqlite3_column_double(stmt, 10)
                let score = 1.0 / (1.0 + max(0.0, -bm25))
                let commitHash = columnText(stmt, 1) ?? ""
                let shortHash = columnText(stmt, 2) ?? ""
                let evidence = GitCommitEvidence(
                    repoPath: repoPath,
                    commitHash: commitHash,
                    shortHash: shortHash,
                    authorName: columnText(stmt, 3) ?? "Unknown",
                    authorDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    messageSubject: columnText(stmt, 5) ?? "",
                    headBranch: columnText(stmt, 6),
                    filesChanged: Int(sqlite3_column_int64(stmt, 7)),
                    additions: columnIntOptional(stmt, 8),
                    deletions: columnIntOptional(stmt, 9),
                    filesSummary: "", // filled below
                    score: score,
                    source: "git-fts"
                )
                hits.append(evidence)
            }
            // Attach small files summary for top hits only.
            var out: [GitCommitEvidence] = []
            for hit in hits.prefix(limit) {
                if let policy, !policy.allows(path: hit.repoPath) { continue }
                let files = (try? fetchCommitFiles(repoPath: hit.repoPath, commitHash: hit.commitHash, limit: 8)) ?? []
                let filteredFiles = files.filter { file in
                    guard let policy else { return true }
                    // Repo is already allowed; also hide explicitly excluded file paths if needed.
                    return policy.allows(path: file.filePath) || isRelativeAllowed(filePath: file.filePath, repoPath: hit.repoPath, policy: policy)
                }
                let summary = filteredFiles.map { f in
                    let a = f.additions.map(String.init) ?? "-"
                    let d = f.deletions.map(String.init) ?? "-"
                    return "\(f.filePath) (+\(a) -\(d))"
                }.joined(separator: "; ")
                out.append(GitCommitEvidence(repoPath: hit.repoPath, commitHash: hit.commitHash, shortHash: hit.shortHash, authorName: hit.authorName, authorDate: hit.authorDate, messageSubject: hit.messageSubject, headBranch: hit.headBranch, filesChanged: hit.filesChanged, additions: hit.additions, deletions: hit.deletions, filesSummary: summary, score: hit.score, source: hit.source))
            }
            return out
        }
    }

    // MARK: - Private

    private func deleteRepoCommits(db: OpaquePointer, repoPath: String) throws {
        // Remove FTS rows for this repo.
        let ftsStmt = try prepare(db: db, sql: "DELETE FROM git_commits_fts WHERE repo_path = ?;")
        defer { sqlite3_finalize(ftsStmt) }
        bindText(ftsStmt, 1, repoPath)
        guard sqlite3_step(ftsStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }

        let filesStmt = try prepare(db: db, sql: "DELETE FROM git_commit_files WHERE repo_path = ?;")
        defer { sqlite3_finalize(filesStmt) }
        bindText(filesStmt, 1, repoPath)
        guard sqlite3_step(filesStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }

        let commitsStmt = try prepare(db: db, sql: "DELETE FROM git_commits WHERE repo_path = ?;")
        defer { sqlite3_finalize(commitsStmt) }
        bindText(commitsStmt, 1, repoPath)
        guard sqlite3_step(commitsStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func insertCommit(db: OpaquePointer, commit: GitCommitRecord, recordedAt: Date) throws {
        let sql = """
        INSERT OR REPLACE INTO git_commits(repo_path, commit_hash, short_hash, author_name, author_date, message_subject, head_branch, files_changed, additions, deletions, recorded_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?);
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, commit.repoPath)
        bindText(stmt, 2, commit.commitHash)
        bindText(stmt, 3, commit.shortHash)
        bindText(stmt, 4, commit.authorName)
        sqlite3_bind_double(stmt, 5, commit.authorDate.timeIntervalSince1970)
        bindText(stmt, 6, commit.messageSubject)
        bindTextOptional(stmt, 7, commit.headBranch)
        sqlite3_bind_int64(stmt, 8, Int64(commit.filesChanged))
        bindIntOptional(stmt, 9, commit.additions)
        bindIntOptional(stmt, 10, commit.deletions)
        sqlite3_bind_double(stmt, 11, recordedAt.timeIntervalSince1970)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func insertCommitFiles(db: OpaquePointer, commit: GitCommitRecord) throws {
        guard !commit.files.isEmpty else { return }
        let sql = """
        INSERT OR REPLACE INTO git_commit_files(repo_path, commit_hash, file_path, additions, deletions, change_status)
        VALUES(?,?,?,?,?,?);
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        for file in commit.files {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bindText(stmt, 1, commit.repoPath)
            bindText(stmt, 2, commit.commitHash)
            bindText(stmt, 3, file.filePath)
            bindIntOptional(stmt, 4, file.additions)
            bindIntOptional(stmt, 5, file.deletions)
            bindTextOptional(stmt, 6, file.changeStatus)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
        }
    }

    private func insertCommitFTS(db: OpaquePointer, commit: GitCommitRecord) throws {
        let sql = """
        INSERT INTO git_commits_fts(repo_path, commit_hash, short_hash, author_name, message_subject, files_text)
        VALUES(?,?,?,?,?,?);
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, commit.repoPath)
        bindText(stmt, 2, commit.commitHash)
        bindText(stmt, 3, commit.shortHash)
        bindText(stmt, 4, commit.authorName)
        bindText(stmt, 5, commit.messageSubject)
        bindText(stmt, 6, commit.filesText)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func upsertRepo(db: OpaquePointer, repo: GitRepoRecord) throws {
        let sql = """
        INSERT INTO git_repos(repo_path, head_branch, last_head_hash, last_scanned_at, last_status, last_error)
        VALUES(?,?,?,?,?,?)
        ON CONFLICT(repo_path) DO UPDATE SET
          head_branch=excluded.head_branch,
          last_head_hash=excluded.last_head_hash,
          last_scanned_at=excluded.last_scanned_at,
          last_status=excluded.last_status,
          last_error=excluded.last_error;
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, repo.repoPath)
        bindTextOptional(stmt, 2, repo.headBranch)
        bindTextOptional(stmt, 3, repo.lastHeadHash)
        bindDoubleOptional(stmt, 4, repo.lastScannedAt?.timeIntervalSince1970)
        bindText(stmt, 5, repo.lastStatus.rawValue)
        bindTextOptional(stmt, 6, repo.lastError)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func isRelativeAllowed(filePath: String, repoPath: String, policy: WatchPolicy) -> Bool {
        // Numstat paths are repo-relative. Treat as allowed when repo is allowed, unless explicitly excluded by absolute match is impossible.
        // We keep it simple and allow relative paths (no absolute leak) when repo itself is allowed.
        if filePath.hasPrefix("/") {
            return policy.allows(path: filePath)
        }
        return policy.allows(path: repoPath)
    }

    private func ftsQuery(from text: String) -> String {
        let stop: Set<String> = ["a","an","the","what","did","i","do","my","me","is","was","were","in","on","for","to","of","and","or","how","show","tell","about","with","from","that","this","it","last","full","give","find","commit","committed","change","changed","recent","recently","file","files"]
        let raw = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "-" && $0 != "." && $0 != "/" })
        var tokens = raw.map(String.init).filter { $0.count > 1 && !stop.contains($0) }
        if tokens.isEmpty { tokens = raw.map(String.init).filter { !$0.isEmpty } }
        if tokens.isEmpty { return "\"\(text.replacingOccurrences(of: "\"", with: ""))\"" }
        func stem(_ t: String) -> String {
            var s = t
            if s.hasSuffix("ing") && s.count > 5 { s = String(s.dropLast(3)) }
            else if s.hasSuffix("ed") && s.count > 4 { s = String(s.dropLast(2)) }
            else if s.hasSuffix("s") && !s.hasSuffix("ss") && s.count > 4 { s = String(s.dropLast(1)) }
            return s
        }
        // Prefer AND for precision; stopwords removed.
        return tokens.map { token in
            let escaped = stem(token.replacingOccurrences(of: "\"", with: ""))
            return "\"\(escaped)\"*"
        }.joined(separator: " AND ")
    }

    private func prepare(db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteStoreError.prepareFailed(err(db))
        }
        return stmt
    }
    private func exec(db: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<Int8>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? err(db)
            if let errMsg { sqlite3_free(errMsg) }
            throw SQLiteStoreError.stepFailed(msg)
        }
    }
    private func err(_ db: OpaquePointer) -> String { String(cString: sqlite3_errmsg(db)) }
    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
    }
    private func bindTextOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value { bindText(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }
    private func bindIntOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: Int?) {
        if let value { sqlite3_bind_int64(stmt, index, Int64(value)) } else { sqlite3_bind_null(stmt, index) }
    }
    private func bindDoubleOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }
    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }
    private func columnDoubleOptional(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return sqlite3_column_double(stmt, index)
    }
    private func columnIntOptional(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }
}
