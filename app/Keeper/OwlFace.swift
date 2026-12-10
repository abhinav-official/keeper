import AppKit

enum OwlFace {
    static let imageName = "OwlFace"

    static func menuBarImage(paused: Bool = false) -> NSImage {
        let image = NSImage(named: imageName) ?? fallbackImage()
        image.isTemplate = !paused
        image.size = NSSize(width: 18, height: 18)
        guard paused else { return image }

        let dimmed = NSImage(size: image.size)
        dimmed.lockFocus()
        image.draw(
            in: NSRect(origin: .zero, size: image.size),
            from: NSRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 0.35
        )
        dimmed.unlockFocus()
        dimmed.isTemplate = false
        dimmed.size = NSSize(width: 18, height: 18)
        return dimmed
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
