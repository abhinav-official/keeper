import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject {
    private let window: NSWindow

    init(sightLimitsModel: WhatKeeperCannotSeeViewModel, chatSettingsStore: ChatSettingsStore, byokKeyStore: any BYOKKeyStore, preferences: PermissionPreferences) {
        let chatModel = ChatSettingsViewModel(store: chatSettingsStore, keyStore: byokKeyStore)
        let root = SettingsView(sightLimitsModel: sightLimitsModel, chatSettingsModel: chatModel, preferences: preferences)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keeper Settings"
        window.contentViewController = NSHostingController(rootView: root)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 480)
        window.center()
        window.setFrameAutosaveName("keeper.settings.window")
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
