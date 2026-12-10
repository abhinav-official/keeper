import AppKit
import SwiftUI

final class PermissionWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: PermissionAskViewModel

    init(model: PermissionAskViewModel) {
        self.model = model
        super.init()
    }

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = PermissionAskView(model: model)
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keeper Permission"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = hosting
        window.delegate = self
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        // If the user closes without completing, the app remains without watching.
        // The ask can be shown again on next launch because hasCompletedFirstRun remains false.
    }
}
