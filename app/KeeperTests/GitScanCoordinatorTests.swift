import XCTest
@testable import Keeper

final class GitScanCoordinatorTests: XCTestCase {
    final class FakeRunner: GitCommandRunning, @unchecked Sendable {
        var result: GitCommandResult
        init(result: GitCommandResult) { self.result = result }
        func run(executable: String, arguments: [String], currentDirectory: String?, timeoutSeconds: TimeInterval, maxOutputBytes: Int) -> GitCommandResult { result }
    }

    func testSkipsRepoOutsidePickedFolderPolicy() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = dir.appendingPathComponent("repo")
        let picked = dir.appendingPathComponent("picked")
        try fm.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: picked, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let dbDir = dir.appendingPathComponent("db")
        try fm.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dbDir))
        try store.open(); defer { store.close() }
        let gitStore = GitStore(store: store)

        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: [picked.path], pausedFolderPaths: [], excludedPaths: [])
        let coordinator = GitScanCoordinator(store: gitStore, detector: GitRepoDetector(fileManager: fm), reader: GitLogReader(runner: FakeRunner(result: GitCommandResult(exitCode: 0, stdout: Data(), stderr: Data(), timedOut: false))), policyProvider: { policy }, storePaths: StorePaths(directoryURL: dbDir))

        coordinator.handleFileEvent(path: repo.appendingPathComponent("file.txt").path)
        let record = try gitStore.fetchRepo(path: PermissionPreferences.normalize(path: repo.path))
        XCTAssertNil(record)
    }

    func testSkipsPausedRepo() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = dir.appendingPathComponent("repo")
        try fm.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let dbDir = dir.appendingPathComponent("db")
        try fm.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dbDir))
        try store.open(); defer { store.close() }
        let gitStore = GitStore(store: store)

        let policy = WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: [dir.path], pausedFolderPaths: [repo.path], excludedPaths: [])
        let coordinator = GitScanCoordinator(store: gitStore, detector: GitRepoDetector(fileManager: fm), reader: GitLogReader(runner: FakeRunner(result: GitCommandResult(exitCode: 0, stdout: Data(), stderr: Data(), timedOut: false))), policyProvider: { policy }, storePaths: StorePaths(directoryURL: dbDir))

        coordinator.handleFileEvent(path: repo.appendingPathComponent("file.txt").path)
        let record = try gitStore.fetchRepo(path: PermissionPreferences.normalize(path: repo.path))
        XCTAssertNil(record)
    }
}
