import Foundation

enum GitRepoStatus: String, Codable, Equatable, Sendable {
    case ok
    case noCommits = "no_commits"
    case notARepo = "not_a_repo"
    case gitUnavailable = "git_unavailable"
    case failed
}

struct GitRepoRecord: Equatable, Sendable {
    let repoPath: String
    let headBranch: String?
    let lastHeadHash: String?
    let lastScannedAt: Date?
    let lastStatus: GitRepoStatus
    let lastError: String?
}

struct GitCommitFileChange: Equatable, Sendable {
    let filePath: String
    let additions: Int?
    let deletions: Int?
    let changeStatus: String?
}

struct GitCommitRecord: Equatable, Sendable {
    let repoPath: String
    let commitHash: String
    let shortHash: String
    let authorName: String
    let authorDate: Date
    let messageSubject: String
    let headBranch: String?
    let filesChanged: Int
    let additions: Int?
    let deletions: Int?
    let files: [GitCommitFileChange]

    var filesText: String {
        let parts = files.prefix(40).map { change in
            let add = change.additions.map(String.init) ?? "-"
            let del = change.deletions.map(String.init) ?? "-"
            return "\(change.filePath) +\(add) -\(del)"
        }
        let joined = parts.joined(separator: "; ")
        if joined.count <= 2000 { return joined }
        return String(joined.prefix(2000))
    }
}

struct GitScanResult: Equatable, Sendable {
    let repoPath: String
    let headBranch: String?
    let headHash: String?
    let status: GitRepoStatus
    let commits: [GitCommitRecord]
    let errorMessage: String?
}

struct GitCommitEvidence: Equatable, Sendable {
    let repoPath: String
    let commitHash: String
    let shortHash: String
    let authorName: String
    let authorDate: Date
    let messageSubject: String
    let headBranch: String?
    let filesChanged: Int
    let additions: Int?
    let deletions: Int?
    let filesSummary: String
    let score: Double
    let source: String
}
