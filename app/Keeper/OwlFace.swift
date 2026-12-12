import AppKit

enum KeeperFaceState: String, Equatable, Sendable {
    case firstRun
    case pausedNoGrant
    case paused
    case error
    case answering
    case indexing
    case noResult
    case idle

    var isMotionEligible: Bool {
        self == .answering || self == .indexing
    }

    var isBlocked: Bool {
        self == .firstRun || self == .pausedNoGrant || self == .paused
    }

    var showsErrorBadge: Bool {
        self == .error
    }
}

struct KeeperFaceInputs: Equatable, Sendable {
    var hasCompletedFirstRun: Bool
    var isPaused: Bool
    var isAccessMissing: Bool
    var isAnswering: Bool
    var isIndexing: Bool
    var lastResultKind: ConversationMessage.Kind?

    init(
        hasCompletedFirstRun: Bool,
        isPaused: Bool,
        isAccessMissing: Bool = false,
        isAnswering: Bool,
        isIndexing: Bool,
        lastResultKind: ConversationMessage.Kind? = nil
    ) {
        self.hasCompletedFirstRun = hasCompletedFirstRun
        self.isPaused = isPaused
        self.isAccessMissing = isAccessMissing
        self.isAnswering = isAnswering
        self.isIndexing = isIndexing
        self.lastResultKind = lastResultKind
    }
}

enum KeeperFaceStateResolver {
    static func resolve(_ inputs: KeeperFaceInputs) -> KeeperFaceState {
        // Precedence (highest first) per S10 plan:
        // 1. blocked (first run / permission ask / no grant / paused) -> dim still
        // 2. answering -> motion (or still working when Reduce Motion on)
        // 3. indexing  -> motion (or still working when Reduce Motion on)
        // 4. error badge (real failure/unavailable) -> still with badge
        // 5. no result / idle -> rest still
        // Blocked always wins. Motion states beat stale error so the face never lies
        // while work is actively happening (D-009: motion only while indexing/answering).
        if !inputs.hasCompletedFirstRun {
            return .firstRun
        }
        if inputs.isPaused {
            return inputs.isAccessMissing ? .pausedNoGrant : .paused
        }
        if inputs.isAnswering {
            return .answering
        }
        if inputs.isIndexing {
            return .indexing
        }
        if inputs.lastResultKind == .failure || inputs.lastResultKind == .unavailable {
            return .error
        }
        if inputs.lastResultKind == .noRecord {
            return .noResult
        }
        return .idle
    }
}

enum OwlFace {
    static let imageName = "OwlFace"
    static let workingImageName1 = "OwlFaceWork1"
    static let workingImageName2 = "OwlFaceWork2"

    static func menuBarImage(for state: KeeperFaceState, reduceMotion: Bool, frame: Int = 0) -> NSImage {
        switch state {
        case .firstRun, .pausedNoGrant, .paused:
            return drawEyes(beakOffsetY: 0, ringScale: 1.0, alpha: 0.35, template: false, badge: false)
        case .error:
            return drawEyes(beakOffsetY: 0, ringScale: 1.0, alpha: 1.0, template: false, badge: true)
        case .answering, .indexing:
            if reduceMotion {
                return drawEyes(beakOffsetY: 0, ringScale: 1.0, alpha: 1.0, template: true, badge: false)
            } else {
                let pulse = frame % 2 == 0
                return drawEyes(beakOffsetY: pulse ? 0.3 : -0.2, ringScale: pulse ? 1.0 : 0.94, alpha: 1.0, template: true, badge: false)
            }
        case .noResult, .idle:
            return drawEyes(beakOffsetY: 0, ringScale: 1.0, alpha: 1.0, template: true, badge: false)
        }
    }

    // Compatibility shim for existing callers/tests.
    static func menuBarImage(paused: Bool = false) -> NSImage {
        menuBarImage(for: paused ? .paused : .idle, reduceMotion: true, frame: 0)
    }

    static func accessibilityLabel(for state: KeeperFaceState) -> String {
        switch state {
        case .firstRun: return "Keeper (needs setup)"
        case .pausedNoGrant: return "Keeper (paused, no access)"
        case .paused: return "Keeper (paused)"
        case .error: return "Keeper (needs attention)"
        case .answering: return "Keeper (finding an answer)"
        case .indexing: return "Keeper (indexing)"
        case .noResult: return "Keeper"
        case .idle: return "Keeper"
        }
    }

    static func tooltipBase(for state: KeeperFaceState) -> String {
        switch state {
        case .firstRun: return "Keeper (needs setup)"
        case .pausedNoGrant: return "Keeper (paused, no Full Disk Access)"
        case .paused: return "Keeper (paused)"
        case .error: return "Keeper (needs attention)"
        case .answering: return "Keeper (finding an answer...)"
        case .indexing: return "Keeper (indexing recent changes...)"
        case .noResult, .idle: return "Keeper"
        }
    }

    // MARK: - Private

    /// Draws the D-013 eyes+beak mark as a menu bar template image.
    /// Same eyes form as the app icon: two rings and a small beak.
    private static func drawEyes(beakOffsetY: CGFloat, ringScale: CGFloat, alpha: CGFloat, template: Bool, badge: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        defer {
            image.unlockFocus()
            image.isTemplate = template
            image.size = size
        }

        let color = NSColor.black.withAlphaComponent(alpha)
        color.setStroke()
        color.setFill()

        let line: CGFloat = 1.4
        let ringW: CGFloat = 5.6 * ringScale
        let ringH: CGFloat = 5.6 * ringScale
        let y: CGFloat = 7.0 - (ringH - 5.6) / 2
        let left = NSBezierPath(ovalIn: NSRect(x: 2.2, y: y, width: ringW, height: ringH))
        let right = NSBezierPath(ovalIn: NSRect(x: 10.2, y: y, width: ringW, height: ringH))
        left.lineWidth = line
        right.lineWidth = line
        left.stroke()
        right.stroke()

        // pupils
        let pupil = NSSize(width: 1.8, height: 1.8)
        NSBezierPath(ovalIn: NSRect(x: 4.1, y: y + (ringH - pupil.height) / 2, width: pupil.width, height: pupil.height)).fill()
        NSBezierPath(ovalIn: NSRect(x: 12.1, y: y + (ringH - pupil.height) / 2, width: pupil.width, height: pupil.height)).fill()

        // small beak
        let beak = NSBezierPath()
        let by = 4.8 + beakOffsetY
        beak.move(to: NSPoint(x: 8.0, y: by + 1.8))
        beak.line(to: NSPoint(x: 9.0, y: by))
        beak.line(to: NSPoint(x: 10.0, y: by + 1.8))
        beak.close()
        beak.fill()

        if badge {
            let badgeRect = NSRect(x: 12.2, y: 0.8, width: 5.2, height: 5.2)
            NSColor.systemOrange.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()
            NSColor.white.withAlphaComponent(0.95).setStroke()
            let dot = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 1.2, dy: 1.2))
            dot.lineWidth = 0.8
            dot.stroke()
        }

        return image
    }
}
