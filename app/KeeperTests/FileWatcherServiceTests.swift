import XCTest
@testable import Keeper

final class FileWatcherServiceTests: XCTestCase {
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

    private func makeService(
        sink: InMemoryWatcherSink = InMemoryWatcherSink(),
        metadata: FakeMetadataReader = FakeMetadataReader(),
        home: String = "/Users/test"
    ) -> (FileWatcherService, InMemoryWatcherSink, FakeMetadataReader) {
        let rules = NoiseRules(version: 1, rules: [
            NoiseRule(id: "apple-user-caches", name: "Apple user caches", matchType: .pathPrefix, pattern: "~/Library/Caches/"),
        ])
        let matcher = NoiseRuleMatcher(rules: rules, homeDirectory: home)
        let service = FileWatcherService(
            scope: WatchScope(roots: [home]),
            matcher: matcher,
            sink: sink,
            metadataReader: metadata
        )
        return (service, sink, metadata)
    }

    func testUserFileEventEmitsFullRecord() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 120])
        let (service, _, _) = makeService(sink: sink, metadata: metadata)
        let now = Date(timeIntervalSince1970: 1000)

        service.handle(path: "/Users/test/Documents/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), now: now)

        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(sink.snapshotRecords().count, 1)
        let record = sink.snapshotRecords()[0]
        XCTAssertEqual(record.path, "/Users/test/Documents/file.txt")
        XCTAssertEqual(record.eventTime, now)
        XCTAssertEqual(record.eventKind, .modified)
        XCTAssertEqual(record.sizeBytesAfter, 120)
        XCTAssertNil(record.appName)
    }

    func testNoiseEventEmitsCountOnly() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Library/Caches/com.apple.Safari/Cache.db": 999])
        let (service, _, _) = makeService(sink: sink, metadata: metadata)
        let now = Date(timeIntervalSince1970: 2000)

        service.handle(path: "/Users/test/Library/Caches/com.apple.Safari/Cache.db", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), now: now)

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 1)
        let noise = sink.snapshotNoiseCounts()[0]
        XCTAssertEqual(noise.ruleID, "apple-user-caches")
        XCTAssertEqual(noise.ruleName, "Apple user caches")
        XCTAssertEqual(noise.count, 1)
    }

    func testNoFileTextReadAtWatchTime() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 50])
        let (service, _, metadataReader) = makeService(sink: sink, metadata: metadata)

        service.handle(path: "/Users/test/Documents/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated))

        // Only metadata (size) lookup is allowed. No content-read API exists on FileMetadataReading.
        XCTAssertEqual(metadataReader.sizeReadPaths, ["/Users/test/Documents/file.txt"])
        XCTAssertEqual(sink.snapshotRecords().count, 1)
    }

    func testSizeChangeUsesPreviousKnownSize() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: ["/Users/test/Documents/file.txt": 100])
        let (service, _, _) = makeService(sink: sink, metadata: metadata)

        service.handle(path: "/Users/test/Documents/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated), now: Date(timeIntervalSince1970: 1))
        metadata.sizesByPath["/Users/test/Documents/file.txt"] = 140
        service.handle(path: "/Users/test/Documents/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), now: Date(timeIntervalSince1970: 2))

        let records = sink.snapshotRecords()
        XCTAssertEqual(records.count, 2)
        XCTAssertNil(records[0].sizeChange) // first seen: no previous baseline
        XCTAssertEqual(records[0].sizeBytesAfter, 100)
        XCTAssertEqual(records[1].sizeChange, 40)
        XCTAssertEqual(records[1].sizeBytesAfter, 140)
    }

    func testPausedOrExcludedPathProducesNoSinkEvents() {
        let sink = InMemoryWatcherSink()
        let metadata = FakeMetadataReader(sizesByPath: [
            "/Users/test/Paused/file.txt": 10,
            "/Users/test/Secret/file.txt": 20,
        ])
        let rules = NoiseRules(version: 1, rules: [])
        let matcher = NoiseRuleMatcher(rules: rules, homeDirectory: "/Users/test")
        let policy = WatchPolicy(
            scopeMode: .fullDiskAccess,
            allowedRoots: ["/Users/test"],
            pausedFolderPaths: ["/Users/test/Paused"],
            excludedPaths: ["/Users/test/Secret"]
        )
        let service = FileWatcherService(
            scope: WatchScope(roots: ["/Users/test"]),
            matcher: matcher,
            sink: sink,
            metadataReader: metadata,
            policy: policy
        )

        service.handle(path: "/Users/test/Paused/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified))
        service.handle(path: "/Users/test/Secret/file.txt", flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified))

        XCTAssertEqual(sink.snapshotRecords().count, 0)
        XCTAssertEqual(sink.snapshotNoiseCounts().count, 0)
        XCTAssertEqual(metadata.sizeReadPaths, [], "Blocked paths must not be metadata-read or recorded")
    }
}
