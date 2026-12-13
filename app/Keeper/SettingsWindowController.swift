import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject {
    private let window: NSWindow

    init(sightLimitsModel: WhatKeeperCannotSeeViewModel, chatSettingsStore: ChatSettingsStore, byokKeyStore: any BYOKKeyStore, preferences: PermissionPreferences) {
        let chatModel = ChatSettingsViewModel(store: chatSettingsStore, keyStore: byokKeyStore)
        let root = SettingsView(sightLimitsModel: sightLimitsModel, chatSettingsModel: chatModel, preferences: preferences)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Keeper Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = false
        window.contentViewController = NSHostingController(rootView: root)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 480)
        window.center()
        window.setFrameAutosaveName("keeper.settings.window.v2")
        self.window = window
        super.init()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var isVisible: Bool { window.isVisible }
    var hostedContentViewController: NSViewController? { window.contentViewController }
}
