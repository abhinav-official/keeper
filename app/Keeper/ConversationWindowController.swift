import AppKit
import SwiftUI

@MainActor
final class ConversationWindowController: NSObject {
    private let window: NSWindow
    private let model: ConversationViewModel

    init(model: ConversationViewModel, onOpenSettings: @escaping () -> Void, onShowMini: (() -> Void)? = nil) {
        self.model = model
        let root = ConversationWindowView(model: model, onOpenSettings: onOpenSettings, onShowMini: onShowMini)
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keeper"
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .automatic
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.minSize = NSSize(width: 760, height: 520)
        window.setFrameAutosaveName("keeper.conversation.window")
        self.window = window
        super.init()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window.orderOut(nil)
    }

    var isVisible: Bool { window.isVisible }
}
