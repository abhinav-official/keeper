import XCTest

final class NoSoundGuardTests: XCTestCase {
    func testNoSoundAPIsInAppSource() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // KeeperTests
            .deletingLastPathComponent() // app
            .appendingPathComponent("Keeper")

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else {
            XCTFail("Could not enumerate app source")
            return
        }

        let forbidden = [
            "NSSound",
            "AVAudioPlayer",
            "AudioServicesPlaySystemSound",
            "playSound",
            "SKAction.playSoundFileNamed",
        ]
        var offenders: [String] = []

        for case let url as URL in enumerator {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for token in forbidden {
                if text.contains(token) {
                    offenders.append("\(url.lastPathComponent): \(token)")
                }
            }
        }

        XCTAssertTrue(offenders.isEmpty, "Sound APIs are not allowed in S10 (state-change silence). Found: \(offenders)")
    }
}
