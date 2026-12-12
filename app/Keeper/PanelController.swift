import AppKit
import SwiftUI

final class KeeperPanel: NSPanel {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let frameDefaultsKey = "keeper.panel.frame"
    static let defaultSize = NSSize(width: 380, height: 460)
    static let minimumSize = NSSize(width: 320, height: 320)

    let panel: KeeperPanel
    private let defaults: UserDefaults
    let viewModel: ConversationViewModel
    private let sightLimitsModel: WhatKeeperCannotSeeViewModel?
    private let chatSettingsStore: ChatSettingsStore
    private let byokKeyStore: any BYOKKeyStore
    private var lastHideTime: Date = .distantPast

    init(
        defaults: UserDefaults = .standard,
        viewModel: ConversationViewModel? = nil,
        sightLimitsModel: WhatKeeperCannotSeeViewModel? = nil,
        chatSettingsStore: ChatSettingsStore? = nil,
        byokKeyStore: (any BYOKKeyStore)? = nil
    ) {
        self.defaults = defaults
        let resolvedSettingsStore = chatSettingsStore ?? ChatSettingsStore(defaults: defaults)
        let resolvedKeyStore = byokKeyStore ?? KeychainBYOKKeyStore()
        let resolvedViewModel = viewModel ?? ConversationViewModel()
        self.viewModel = resolvedViewModel
        self.sightLimitsModel = sightLimitsModel
        self.chatSettingsStore = resolvedSettingsStore
        self.byokKeyStore = resolvedKeyStore

        let panel = KeeperPanel(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.minSize = Self.minimumSize
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let rootView = ConversationView(
            model: resolvedViewModel,
            sightLimitsModel: sightLimitsModel,
            chatSettingsStore: resolvedSettingsStore,
            byokKeyStore: resolvedKeyStore
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: Self.defaultSize)
        panel.contentView = hostingView

        self.panel = panel
        super.init()

        panel.delegate = self
        panel.onEscape = { [weak self] in
            self?.hidePanel()
        }

        restorePanelSize()
    }

    func togglePanel(relativeTo statusButton: NSStatusBarButton?) {
        if panel.isVisible {
            hidePanel()
        } else if Date().timeIntervalSince(lastHideTime) < 0.25 {
            // The click that resigned key already hid the panel; don't reopen.
            return
        } else {
            showPanel(relativeTo: statusButton)
        }
    }

    func showPanel(relativeTo statusButton: NSStatusBarButton?) {
        positionPanel(relativeTo: statusButton)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hidePanel() {
        savePanelSize()
        panel.orderOut(nil)
        lastHideTime = Date()
    }

    func handleEscape() {
        hidePanel()
    }

    func handleResignKey() {
        hidePanel()
    }

    func windowDidResignKey(_ notification: Notification) {
        handleResignKey()
    }

    func windowDidResize(_ notification: Notification) {
        savePanelSize()
    }

    func windowWillClose(_ notification: Notification) {
        savePanelSize()
    }

    private func positionPanel(relativeTo statusButton: NSStatusBarButton?) {
        let size = panel.frame.size
        guard let button = statusButton, let buttonWindow = button.window else {
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                let origin = NSPoint(
                    x: frame.midX - size.width / 2,
                    y: frame.maxY - size.height - 8
                )
                panel.setFrameOrigin(origin)
            }
            return
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)
        let x = buttonRectOnScreen.midX - size.width / 2
        let y = buttonRectOnScreen.minY - size.height - 8
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func restorePanelSize() {
        guard let raw = defaults.string(forKey: Self.frameDefaultsKey) else { return }
        let parts = raw.split(separator: ",")
        guard parts.count == 2,
              let width = Double(parts[0]),
              let height = Double(parts[1]),
              width >= Self.minimumSize.width,
              height >= Self.minimumSize.height else { return }
        let current = panel.frame
        panel.setFrame(NSRect(x: current.origin.x, y: current.origin.y, width: width, height: height), display: false)
    }

    private func savePanelSize() {
        let size = panel.frame.size
        defaults.set("\(Int(size.width)),\(Int(size.height))", forKey: Self.frameDefaultsKey)
    }
}
