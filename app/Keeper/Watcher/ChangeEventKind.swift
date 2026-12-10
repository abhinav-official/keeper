import Foundation

enum ChangeEventKind: String, Codable, Equatable, Sendable {
    case created
    case modified
    case deleted
    case renamed
    case other

    init(fseventsFlags: UInt32) {
        let flags = Int(fseventsFlags)
        let removed = (flags & kFSEventStreamEventFlagItemRemoved) != 0
        let renamed = (flags & kFSEventStreamEventFlagItemRenamed) != 0
        let created = (flags & kFSEventStreamEventFlagItemCreated) != 0
        let modified = (flags & kFSEventStreamEventFlagItemModified) != 0
            || (flags & kFSEventStreamEventFlagItemInodeMetaMod) != 0
            || (flags & kFSEventStreamEventFlagItemFinderInfoMod) != 0
            || (flags & kFSEventStreamEventFlagItemXattrMod) != 0

        if removed {
            self = .deleted
        } else if renamed {
            self = .renamed
        } else if created {
            self = .created
        } else if modified {
            self = .modified
        } else {
            self = .other
        }
    }
}
