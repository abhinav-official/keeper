import Foundation

enum TextReadError: Error, Equatable, Sendable {
    case missing
    case tooLarge(Int64)
    case binaryOrUnreadable
}

struct TextFileReader: Sendable {
    let maxBytes: Int64

    init(maxBytes: Int64 = 1_048_576) { // 1 MB default (light and fast)
        self.maxBytes = max(1, maxBytes)
    }

    func read(path: String) throws -> String {
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            throw TextReadError.missing
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if size > maxBytes {
            throw TextReadError.tooLarge(size)
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoSuchFileError {
                throw TextReadError.missing
            }
            throw TextReadError.binaryOrUnreadable
        }
        if data.count > Int(maxBytes) {
            throw TextReadError.tooLarge(Int64(data.count))
        }
        if looksBinary(data) {
            throw TextReadError.binaryOrUnreadable
        }
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        if let s = String(data: data, encoding: .isoLatin1) { return s }
        throw TextReadError.binaryOrUnreadable
    }

    private func looksBinary(_ data: Data) -> Bool {
        if data.isEmpty { return false }
        let sample = data.prefix(8192)
        if sample.contains(0) { return true }
        // Heuristic: too many control chars (excluding common whitespace)
        var controls = 0
        for b in sample {
            if b < 0x20 && b != 0x09 && b != 0x0A && b != 0x0D && b != 0x0C {
                controls += 1
            }
        }
        return controls > sample.count / 10
    }
}
