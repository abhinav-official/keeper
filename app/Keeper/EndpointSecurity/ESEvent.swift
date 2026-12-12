import Foundation

/// Pure, testable representation of an Endpoint Security file event.
/// This type does not import EndpointSecurity so mapping logic can be tested
/// without entitlement or the ES runtime.
struct ESEvent: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case create
        case write
        case truncate
        case rename
        case unlink
        case close(modified: Bool)
    }

    struct Process: Equatable, Sendable {
        let displayName: String?
        let executableName: String?

        init(displayName: String? = nil, executableName: String? = nil) {
            self.displayName = displayName
            self.executableName = executableName
        }

        /// D-002/D-003/S9: prefer app display name, then executable name, else nil.
        /// Never guess. Empty/whitespace-only names are treated as missing.
        var resolvedAppName: String? {
            if let name = Self.cleaned(displayName) { return name }
            if let name = Self.cleaned(executableName) { return name }
            return nil
        }

        private static func cleaned(_ value: String?) -> String? {
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    let action: Action
    let path: String
    let eventTime: Date
    let process: Process

    init(action: Action, path: String, eventTime: Date, process: Process = Process()) {
        self.action = action
        self.path = path
        self.eventTime = eventTime
        self.process = process
    }
}
