import Foundation

protocol FileMetadataReading: Sendable {
    func sizeBytes(at path: String) -> Int64?
}

struct DefaultFileMetadataReader: FileMetadataReading, Sendable {
    func sizeBytes(at path: String) -> Int64? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            if let number = attributes[.size] as? NSNumber {
                return number.int64Value
            }
            if let size = attributes[.size] as? Int64 {
                return size
            }
            return nil
        } catch {
            return nil
        }
    }
}
