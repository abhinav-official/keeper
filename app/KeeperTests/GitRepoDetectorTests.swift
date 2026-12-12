import XCTest
@testable import Keeper

final class GitRepoDetectorTests: XCTestCase {
    func testFindsRepoRootByWalkingUp() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("a/b/c")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("file.txt")
        try "hi".data(using: .utf8)!.write(to: file)

        let detector = GitRepoDetector(fileManager: fm, maxAncestorDepth: 20)
        let found = detector.repoRoot(forFilePath: file.path)
        XCTAssertEqual(found, PermissionPreferences.normalize(path: root.path))
    }

    func testReturnsNilOutsideRepo() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("a/b")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = nested.appendingPathComponent("file.txt")
        try "hi".data(using: .utf8)!.write(to: file)

        let detector = GitRepoDetector(fileManager: fm, maxAncestorDepth: 20)
        XCTAssertNil(detector.repoRoot(forFilePath: file.path))
    }

    func testAcceptsWorktreeGitFile() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("src")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        // .git file (worktree) instead of directory
        try "gitdir: /tmp/fake".data(using: .utf8)!.write(to: root.appendingPathComponent(".git"))
        let file = nested.appendingPathComponent("main.swift")
        try "print(1)".data(using: .utf8)!.write(to: file)

        let detector = GitRepoDetector(fileManager: fm)
        XCTAssertEqual(detector.repoRoot(forFilePath: file.path), PermissionPreferences.normalize(path: root.path))
    }

    func testFindsNearestNestedRepo() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outer = root.appendingPathComponent("outer")
        let inner = outer.appendingPathComponent("inner")
        try fm.createDirectory(at: inner, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: outer.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: inner.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let file = inner.appendingPathComponent("f.txt")
        try "x".data(using: .utf8)!.write(to: file)

        let detector = GitRepoDetector(fileManager: fm)
        XCTAssertEqual(detector.repoRoot(forFilePath: file.path), PermissionPreferences.normalize(path: inner.path))
    }
}
