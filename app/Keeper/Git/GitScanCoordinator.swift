import Foundation

final class GitScanCoordinator: @unchecked Sendable {
    private let store: GitStore
    private let detector: GitRepoDetector
    private let reader: GitLogReader
    private let policyProvider: () -> WatchPolicy
    private let storePaths: StorePaths

    private let lock = NSLock()
    private var lastScanByRepo: [String: Date] = [:]
    private let minRescanInterval: TimeInterval = 60

    init(store: GitStore,
         detector: GitRepoDetector = GitRepoDetector(),
         reader: GitLogReader = GitLogReader(),
         policyProvider: @escaping () -> WatchPolicy,
         storePaths: StorePaths = .default()) {
        self.store = store
        self.detector = detector
        self.reader = reader
        self.policyProvider = policyProvider
        self.storePaths = storePaths
    }

    func handleFileEvent(path: String) {
        let policy = policyProvider()
        let normalized = PermissionPreferences.normalize(path: path)
        guard !normalized.isEmpty else { return }
        guard policy.allows(path: normalized) else { return }
        guard !isStoreInternal(path: normalized) else { return }
        guard !isGitInternalPath(normalized) else { return }

        guard let repoRoot = detector.repoRoot(forFilePath: normalized) else { return }
        scanIfNeeded(repoRoot: repoRoot, policy: policy, force: false)
    }

    func backfillFromEventPaths(_ paths: [String], limit: Int = 2000) {
        let policy = policyProvider()
        var seenRepos: Set<String> = []
        for path in paths.prefix(limit) {
            let normalized = PermissionPreferences.normalize(path: path)
            guard !normalized.isEmpty else { continue }
            guard policy.allows(path: normalized) else { continue }
            guard !isStoreInternal(path: normalized) else { continue }
            guard !isGitInternalPath(normalized) else { continue }
            guard let repoRoot = detector.repoRoot(forFilePath: normalized) else { continue }
            if seenRepos.contains(repoRoot) { continue }
            seenRepos.insert(repoRoot)
            scanIfNeeded(repoRoot: repoRoot, policy: policy, force: false)
        }
    }

    func scanAllowedRoots() {
        let policy = policyProvider()
        for root in policy.allowedRoots {
            let normalizedRoot = PermissionPreferences.normalize(path: root)
            guard !normalizedRoot.isEmpty else { continue }
            guard policy.allows(path: normalizedRoot) else { continue }
            scanRootCandidate(normalizedRoot, policy: policy)
            // One level of immediate children only (bounded, no recursive home walk).
            let children = (try? FileManager.default.contentsOfDirectory(atPath: normalizedRoot)) ?? []
            for name in children.prefix(200) {
                if name == ".git" { continue }
                let child = URL(fileURLWithPath: normalizedRoot).appendingPathComponent(name).path
                scanRootCandidate(child, policy: policy)
            }
        }
    }

    func scanRepoNow(repoRoot: String, force: Bool = true) {
        let policy = policyProvider()
        scanIfNeeded(repoRoot: PermissionPreferences.normalize(path: repoRoot), policy: policy, force: force)
    }

    private func scanRootCandidate(_ path: String, policy: WatchPolicy) {
        let normalized = PermissionPreferences.normalize(path: path)
        guard !normalized.isEmpty else { return }
        guard policy.allows(path: normalized) else { return }
        guard !isStoreInternal(path: normalized) else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else { return }
        let gitPath = URL(fileURLWithPath: normalized).appendingPathComponent(".git").path
        guard FileManager.default.fileExists(atPath: gitPath) else { return }
        scanIfNeeded(repoRoot: normalized, policy: policy, force: false)
    }

    private func scanIfNeeded(repoRoot: String, policy: WatchPolicy, force: Bool) {
        let normalizedRepo = PermissionPreferences.normalize(path: repoRoot)
        guard !normalizedRepo.isEmpty else { return }
        guard policy.allows(path: normalizedRepo) else { return }
        guard !isStoreInternal(path: normalizedRepo) else { return }

        let now = Date()
        lock.lock()
        let last = lastScanByRepo[normalizedRepo]
        lock.unlock()
        if !force, let last, now.timeIntervalSince(last) < minRescanInterval {
            return
        }

        let existing = try? store.fetchRepo(path: normalizedRepo)
        if !force, let existingHash = existing?.lastHeadHash, !existingHash.isEmpty {
            if let currentHead = reader.headHash(repoPath: normalizedRepo), currentHead == existingHash {
                lock.lock(); lastScanByRepo[normalizedRepo] = now; lock.unlock()
                // Refresh scanned-at/status but keep commits.
                try? store.recordScanStatus(repoPath: normalizedRepo, headBranch: existing?.headBranch, headHash: existingHash, status: existing?.lastStatus ?? .ok, errorMessage: existing?.lastError, scannedAt: now)
                return
            }
        }

        // Re-check policy before expensive scan.
        let policyNow = policyProvider()
        guard policyNow.allows(path: normalizedRepo) else { return }

        let result = reader.scan(repoPath: normalizedRepo)
        // Never store diff text; result contains metadata only.
        do {
            switch result.status {
            case .ok:
                try store.replaceCommits(repoPath: normalizedRepo, commits: result.commits, scannedAt: now, headBranch: result.headBranch, headHash: result.headHash, status: .ok, errorMessage: nil)
            case .noCommits:
                try store.replaceCommits(repoPath: normalizedRepo, commits: [], scannedAt: now, headBranch: result.headBranch, headHash: result.headHash, status: .noCommits, errorMessage: nil)
            case .notARepo, .gitUnavailable, .failed:
                try store.recordScanStatus(repoPath: normalizedRepo, headBranch: result.headBranch, headHash: result.headHash, status: result.status, errorMessage: result.errorMessage, scannedAt: now)
            }
        } catch {
            // Do not crash; failure is plain/internal.
            NSLog("Keeper: git scan store failed for repo")
        }

        lock.lock(); lastScanByRepo[normalizedRepo] = now; lock.unlock()
    }

    private func isStoreInternal(path: String) -> Bool {
        let storeRoot = PermissionPreferences.normalize(path: storePaths.directoryURL.path)
        let p = PermissionPreferences.normalize(path: path)
        if p == storeRoot { return true }
        let prefix = storeRoot.hasSuffix("/") ? storeRoot : storeRoot + "/"
        return p.hasPrefix(prefix)
    }

    private func isGitInternalPath(_ path: String) -> Bool {
        // .git internals are noise and must never be indexed/scanned as user files.
        let p = PermissionPreferences.normalize(path: path)
        if p.hasSuffix("/.git") { return true }
        if p.contains("/.git/") { return true }
        return false
    }
}
