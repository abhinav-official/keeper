import Foundation

struct ChangeRecord: Equatable, Codable, Identifiable, Sendable {
    let id: UUID
    let path: String
    let eventTime: Date
    let eventKind: ChangeEventKind
    let sizeBytesAfter: Int64?
    let sizeChange: Int64?
    let appName: String?

    init(
        id: UUID = UUID(),
        path: String,
        eventTime: Date,
        eventKind: ChangeEventKind,
        sizeBytesAfter: Int64?,
        sizeChange: Int64?,
        appName: String? = nil
    ) {
        self.id = id
        self.path = path
        self.eventTime = eventTime
        self.eventKind = eventKind
        self.sizeBytesAfter = sizeBytesAfter
        self.sizeChange = sizeChange
        // D-002/D-003: writing app name starts at level C (S9). Level B keeps this nil.
        self.appName = appName
    }
}
