import XCTest
@testable import Keeper

final class IndexableFilePolicyTests: XCTestCase {
    func testAllowsInScopeTextFile() {
        let policy = makePolicy(scopeMode: .pickedFolders, roots: ["/tmp/keeper-test"])
        XCTAssertNil(policy.evaluate(path: "/tmp/keeper-test/notes.md", fileSize: 100))
    }

    func testBlocksPausedPath() {
        let policy = makePolicy(scopeMode: .fullDiskAccess, roots: ["/Users/test"], paused: ["/Users/test/Paused"])
        XCTAssertEqual(policy.evaluate(path: "/Users/test/Paused/file.md", fileSize: 100), .notAllowedByPolicy)
    }

    func testBlocksExcludedPath() {
        let policy = makePolicy(scopeMode: .fullDiskAccess, roots: ["/Users/test"], excluded: ["/Users/test/Secret"])
        XCTAssertEqual(policy.evaluate(path: "/Users/test/Secret/file.md", fileSize: 100), .notAllowedByPolicy)
    }

    func testBlocksNoisePath() {
        let noise = NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: [
            NoiseRule(id: "logs", name: "Logs", matchType: .pathPrefix, pattern: "/Users/test/Library/Logs/")
        ]))
        let policy = IndexableFilePolicy(
            watchPolicy: WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/Users/test"], pausedFolderPaths: [], excludedPaths: []),
            noiseMatcher: noise,
            storePaths: .default()
        )
        XCTAssertEqual(policy.evaluate(path: "/Users/test/Library/Logs/app.log", fileSize: 10), IndexSkipReason.noisePath)
    }

    func testBlocksUnsupportedType() {
        let policy = makePolicy(scopeMode: .pickedFolders, roots: ["/tmp/keeper-test"])
        XCTAssertEqual(policy.evaluate(path: "/tmp/keeper-test/image.png", fileSize: 100), .unsupportedFileType)
    }

    func testBlocksTooLarge() {
        let policy = makePolicy(scopeMode: .pickedFolders, roots: ["/tmp/keeper-test"], maxBytes: 100)
        XCTAssertEqual(policy.evaluate(path: "/tmp/keeper-test/notes.md", fileSize: 1000), .tooLarge)
    }

    func testBlocksKeeperStorePaths() {
        let storePaths = StorePaths(directoryURL: URL(fileURLWithPath: "/tmp/keeper-store"), databaseName: "keeper.sqlite", backupName: "keeper.backup.sqlite")
        let policy = IndexableFilePolicy(
            watchPolicy: WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/tmp"], pausedFolderPaths: [], excludedPaths: []),
            noiseMatcher: NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: [])),
            storePaths: storePaths
        )
        XCTAssertEqual(policy.evaluate(path: "/tmp/keeper-store/keeper.sqlite"), .internalKeeperPath)
        XCTAssertEqual(policy.evaluate(path: "/tmp/keeper-store/keeper.sqlite-wal"), .internalKeeperPath)
    }

    private func makePolicy(scopeMode: KeeperScopeMode, roots: [String], paused: [String] = [], excluded: [String] = [], maxBytes: Int64 = 1_048_576) -> IndexableFilePolicy {
        let watchPolicy = WatchPolicy(scopeMode: scopeMode, allowedRoots: roots, pausedFolderPaths: paused, excludedPaths: excluded)
        return IndexableFilePolicy(watchPolicy: watchPolicy, noiseMatcher: NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: [])), storePaths: StorePaths(directoryURL: URL(fileURLWithPath: "/tmp/keeper-store")), maxBytes: maxBytes)
    }
}
