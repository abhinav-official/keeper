import XCTest
@testable import Keeper

final class TextFileReaderTests: XCTestCase {
    func testReadsUTF8Text() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("note.txt")
        try "Hello Keeper".write(to: file, atomically: true, encoding: .utf8)
        let text = try TextFileReader().read(path: file.path)
        XCTAssertEqual(text, "Hello Keeper")
    }

    func testMissingFileThrows() {
        let reader = TextFileReader()
        XCTAssertThrowsError(try reader.read(path: "/tmp/keeper-missing-\(UUID().uuidString).txt")) { error in
            XCTAssertEqual(error as? TextReadError, .missing)
        }
    }

    func testTooLargeFileThrows() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("big.txt")
        try String(repeating: "a", count: 2048).write(to: file, atomically: true, encoding: .utf8)
        let reader = TextFileReader(maxBytes: 100)
        XCTAssertThrowsError(try reader.read(path: file.path)) { error in
            guard case .tooLarge = error as? TextReadError else {
                return XCTFail("Expected tooLarge")
            }
        }
    }

    func testBinaryFileThrows() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("bin.dat")
        try Data([0x00, 0x01, 0x02, 0x03, 0x00, 0xFF]).write(to: file)
        XCTAssertThrowsError(try TextFileReader().read(path: file.path)) { error in
            XCTAssertEqual(error as? TextReadError, .binaryOrUnreadable)
        }
    }
}
