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
        let base: NSImage
        switch state {
        case .firstRun, .pausedNoGrant, .paused:
            base = load(imageName)
            return dimmed(image: base, alpha: 0.35, template: false)
        case .error:
            return badged(image: load(imageName))
        case .answering, .indexing:
            if reduceMotion {
                base = load(workingImageName1)
            } else {
                base = frame % 2 == 0 ? load(workingImageName1) : load(workingImageName2)
            }
            return templated(image: base)
        case .noResult, .idle:
            base = load(imageName)
            return templated(image: base)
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

    private static func load(_ name: String) -> NSImage {
        let image = NSImage(named: name) ?? fallbackImage()
        image.size = NSSize(width: 18, height: 18)
        return image
    }

    private static func templated(image: NSImage) -> NSImage {
        let copy = (image.copy() as? NSImage) ?? image
        copy.isTemplate = true
        copy.size = NSSize(width: 18, height: 18)
        return copy
    }

    private static func dimmed(image: NSImage, alpha: CGFloat, template: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let out = NSImage(size: size)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .sourceOver,
                   fraction: alpha)
        out.unlockFocus()
        out.isTemplate = template
        out.size = size
        return out
    }

    private static func badged(image: NSImage) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let out = NSImage(size: size)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .sourceOver,
                   fraction: 1.0)
        // Small error badge (bottom-right). Uses system colors only.
        let badgeRect = NSRect(x: 11.5, y: 0.5, width: 6, height: 6)
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn: badgeRect).fill()
        NSColor.white.withAlphaComponent(0.95).setStroke()
        let dot = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 1.2, dy: 1.2))
        dot.lineWidth = 0.8
        dot.stroke()
        out.unlockFocus()
        out.isTemplate = false
        out.size = size
        return out
    }

    private static func fallbackImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        let oval = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 14, height: 14))
        NSColor.black.setFill()
        oval.fill()
        image.unlockFocus()
        return image
    }
}
