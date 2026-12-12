import XCTest
@testable import Keeper

final class EndpointSecurityEventMapperTests: XCTestCase {
    private func makeMatcher(home: String = "/Users/test") -> NoiseRuleMatcher {
        let rules = NoiseRules(version: 1, rules: [
            NoiseRule(id: "apple-user-caches", name: "Apple user caches", matchType: .pathPrefix, pattern: "~/Library/Caches/"),
            NoiseRule(id: "git-internal", name: "Git internal churn", matchType: .glob, pattern: "**/.git/**"),
            NoiseRule(id: "keeper-store", name: "Keeper internal store", matchType: .pathPrefix, pattern: "~/Library/Application Support/Keeper/"),
        ])
        return NoiseRuleMatcher(rules: rules, homeDirectory: home)
    }

    private func makeHandler(
        sink: InMemoryWatcherSink = InMemoryWatcherSink(),
        metadata: FakeMetadataReader = FakeMetadataReader(),
        policy: WatchPolicy? = nil,
        deduper: EventDeduper = EventDeduper(window: 1.0),
        home: String = "/Users/test"
    ) -> (EndpointSecurityEventHandler, InMemoryWatcherSink, FakeMetadataReader) {
        let handler = EndpointSecurityEventHandler(
            matcher: makeMatcher(home: home),
            sink: sink,
            metadataReader: metadata,
            policy: policy,
            deduper: deduper
        )
        return (handler, sink, metadata)
    }

    private final class FakeMetadataReader: FileMetadataReading, @unchecked Sendable {
        var sizesByPath: [String: Int64]
        private(set) var sizeReadPaths: [String] = []

        init(sizesByPath: [String: Int64] = [:]) {
            self.sizesByPath = sizesByPath
        }

        func sizeBytes(at path: String) -> Int64? {
            sizeReadPaths.append(path)
            return sizesByPath[path]
        }
    }

    func testMapsCreateWriteTruncateRenameUnlinkCloseModified() {
        let now = Date(timeIntervalSince1970: 100)
        let proc = ESEvent.Process(displayName: "TextEdit", executableName: "TextEdit")

        let cases: [(ESEvent.Action, ChangeEventKind, Int64?)] = [
            (.create, .created, 10),
            (.write, .modified, 20),
            (.truncate, .modified, 0),
            (.rename, .renamed, 30),
            (.unlink, .deleted, nil),
            (.close(modified: true), .modified, 40),
        ]

        for (action, expectedKind, expectedSizeAfter) in cases {
            let event = ESEvent(action: action, path: "/Users/test/Documents/file.txt", eventTime: now, process: proc)
            let mapped = ESEventMapper.map(event, sizeBytesAfter: 99, previousSizeBytes: 50)
            XCTAssertNotNil(mapped, "action \(action) should map")
            guard let record = mapped?.record else { continue }
            XCTAssertEqual(record.path, "/Users/test/Documents/file.txt")
            XCTAssertEqual(record.eventKind, expectedKind)
            XCTAssertEqual(record.eventTime, now)
            XCTAssertEqual(record.appName, "TextEdit")
            if expectedKind == .deleted {
                XCTAssertNil(record.sizeBytesAfter)
                XCTAssertNil(record.sizeChange)
            } else {
                XCTAssertEqual(record.sizeBytesAfter, 99)
                XCTAssertEqual(record.sizeChange, 49)
            }
            _ = expectedSizeAfter
        }
    }

    func testCloseModifiedFalseIsDropped() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 1])
        let (handler, _, meta) = makeHandler(sink: sink, metadata: metadata)

        handler.handle(ESEvent(action: .close(modified: false), path: "/Users/test/Documents/file.txt", eventTime: Date(), process: .init(displayName: "TextEdit")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(meta.sizeReadPaths, [], "dropped close must not stat metadata")
    }

    func testNoisePathFromCEventCountsOnly() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Library/Caches/com.apple.Safari/Cache.db": 99])
        let (handler, _, meta) = makeHandler(sink: sink, metadata: metadata)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Library/Caches/com.apple.Safari/Cache.db", eventTime: Date(timeIntervalSince1970: 1), process: .init(executableName: "Safari")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 1)
        XCTAssertEqual(sink.snapshotNoiseCounts()[0].ruleID, "apple-user-caches")
        XCTAssertEqual(meta.sizeReadPaths, [], "noise path must not be metadata-read")
    }

    func testPausedPathFromCEventIsDropped() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Paused/file.txt": 10])
        let policy = WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/Users/test"], pausedFolderPaths: ["/Users/test/Paused"], excludedPaths: [])
        let (handler, _, meta) = makeHandler(sink: sink, metadata: metadata, policy: policy)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Paused/file.txt", eventTime: Date(), process: .init(displayName: "TextEdit")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(meta.sizeReadPaths, [])
    }

    func testExcludedPathFromCEventIsDropped() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Secret/file.txt": 10])
        let policy = WatchPolicy(scopeMode: .fullDiskAccess, allowedRoots: ["/Users/test"], pausedFolderPaths: [], excludedPaths: ["/Users/test/Secret"])
        let (handler, _, meta) = makeHandler(sink: sink, metadata: metadata, policy: policy)

        handler.handle(ESEvent(action: .create, path: "/Users/test/Secret/file.txt", eventTime: Date(), process: .init(displayName: "TextEdit")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(meta.sizeReadPaths, [])
    }

    func testPickedFolderModeBlocksPathOutsidePickedRoot() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Other/file.txt": 10])
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: ["/Users/test/Allowed"], pausedFolderPaths: [], excludedPaths: [])
        let (handler, _, meta) = makeHandler(sink: sink, metadata: metadata, policy: policy)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Other/file.txt", eventTime: Date(), process: .init(displayName: "TextEdit")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(meta.sizeReadPaths, [])
    }

    func testAppNameIsNilWhenProcessNameMissing() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 5])
        let (handler, _, _) = makeHandler(sink: sink, metadata: metadata)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/file.txt", eventTime: Date(timeIntervalSince1970: 1), process: .init(displayName: nil, executableName: nil)))

        XCTAssertEqual(sink.snapshotRecords().count, 1)
        XCTAssertNil(sink.snapshotRecords()[0].appName)
    }

    func testAppNamePrefersDisplayNameThenExecutableThenNil() {
        XCTAssertEqual(ESEvent.Process(displayName: "TextEdit", executableName: "TextEditBin").resolvedAppName, "TextEdit")
        XCTAssertEqual(ESEvent.Process(displayName: "  ", executableName: "bash").resolvedAppName, "bash")
        XCTAssertNil(ESEvent.Process(displayName: "", executableName: "   ").resolvedAppName)
        XCTAssertNil(ESEvent.Process(displayName: nil, executableName: nil).resolvedAppName)
    }

    func testDedupDropsDuplicateWithinOneSecondWindow() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 10])
        let (handler, _, _) = makeHandler(sink: sink, metadata: metadata, deduper: EventDeduper(window: 1.0))
        let t0 = Date(timeIntervalSince1970: 100)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/file.txt", eventTime: t0, process: .init(displayName: "TextEdit")))
        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/file.txt", eventTime: t0.addingTimeInterval(0.5), process: .init(displayName: "TextEdit")))
        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/file.txt", eventTime: t0.addingTimeInterval(1.1), process: .init(displayName: "TextEdit")))

        XCTAssertEqual(sink.snapshotRecords().count, 2)
    }

    func testDedupIsPerPathKindAppName() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: [
            "/Users/test/Documents/a.txt": 1,
            "/Users/test/Documents/b.txt": 2,
        ])
        let (handler, _, _) = makeHandler(sink: sink, metadata: metadata, deduper: EventDeduper(window: 1.0))
        let t0 = Date(timeIntervalSince1970: 100)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/a.txt", eventTime: t0, process: .init(displayName: "TextEdit")))
        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/b.txt", eventTime: t0, process: .init(displayName: "TextEdit")))
        handler.handle(ESEvent(action: .create, path: "/Users/test/Documents/a.txt", eventTime: t0, process: .init(displayName: "TextEdit")))
        handler.handle(ESEvent(action: .write, path: "/Users/test/Documents/a.txt", eventTime: t0, process: .init(displayName: "Xcode")))

        XCTAssertEqual(sink.snapshotRecords().count, 4)
    }

    func testGitInternalPathIsIgnoredAsNoiseNotFullRecord() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/project/.git/HEAD": 1])
        let (handler, _, _) = makeHandler(sink: sink, metadata: metadata)

        handler.handle(ESEvent(action: .write, path: "/Users/test/project/.git/HEAD", eventTime: Date(), process: .init(displayName: "git")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 1)
    }

    func testKeeperStoreInternalPathIsIgnoredAsNoise() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Library/Application Support/Keeper/keeper.sqlite-wal": 1])
        let (handler, _, _) = makeHandler(sink: sink, metadata: metadata)

        handler.handle(ESEvent(action: .write, path: "/Users/test/Library/Application Support/Keeper/keeper.sqlite-wal", eventTime: Date(), process: .init(displayName: "Keeper")))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 1)
    }
}
