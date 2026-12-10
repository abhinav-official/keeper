import XCTest
@testable import Keeper

final class ChangeRecordTests: XCTestCase {
    func testLevelBRecordHasNoAppName() {
        let record = ChangeRecord(
            path: "/Users/test/Documents/file.txt",
            eventTime: Date(timeIntervalSince1970: 100),
            eventKind: .modified,
            sizeBytesAfter: 120,
            sizeChange: 20,
            appName: nil
        )

        XCTAssertEqual(record.path, "/Users/test/Documents/file.txt")
        XCTAssertEqual(record.eventKind, .modified)
        XCTAssertEqual(record.sizeBytesAfter, 120)
        XCTAssertEqual(record.sizeChange, 20)
        XCTAssertNil(record.appName, "D-002/D-003: writing app name starts at level C (S9)")
    }

    func testDeletedEventCarriesNilSizeAfter() {
        let record = ChangeRecord(
            path: "/Users/test/Documents/gone.txt",
            eventTime: Date(timeIntervalSince1970: 200),
            eventKind: .deleted,
            sizeBytesAfter: nil,
            sizeChange: nil,
            appName: nil
        )

        XCTAssertEqual(record.eventKind, .deleted)
        XCTAssertNil(record.sizeBytesAfter)
        XCTAssertNil(record.sizeChange)
    }
}
