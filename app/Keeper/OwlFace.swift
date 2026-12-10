import AppKit

enum OwlFace {
    static let imageName = "OwlFace"

    static func menuBarImage() -> NSImage {
        let image = NSImage(named: imageName) ?? fallbackImage()
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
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
