import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject {
    private let window: NSWindow

    init(sightLimitsModel: WhatKeeperCannotSeeViewModel, chatSettingsStore: ChatSettingsStore, byokKeyStore: any BYOKKeyStore, preferences: PermissionPreferences) {
        let chatModel = ChatSettingsViewModel(store: chatSettingsStore, keyStore: byokKeyStore)
        let root = SettingsView(sightLimitsModel: sightLimitsModel, chatSettingsModel: chatModel, preferences: preferences)
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keeper Settings"
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("keeper.settings.window")
        self.window = window
        super.init()
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
