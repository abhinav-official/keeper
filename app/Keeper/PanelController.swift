import AppKit
import SwiftUI

extension Notification.Name {
    static let keeperExpandRequested = Notification.Name("keeperExpandRequested")
    static let keeperOpenSettingsRequested = Notification.Name("keeperOpenSettingsRequested")
}

final class KeeperPanel: NSPanel {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    /// Scroll that reaches the panel (gap between cards, edge of the
    /// message list) stops here. It must never chain to the app behind.
    override func scrollWheel(with event: NSEvent) {}
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosts the floating SwiftUI surface while owning every click in the panel frame.
/// Transparent borderless panels can otherwise let clicks fall through clear pixels.
final class HitOwningHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }
        return super.hitTest(point) ?? self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Swallow scroll in gaps the SwiftUI ScrollView does not own.
    /// The ScrollView itself still gets scroll first when cursor is on it.
    override func scrollWheel(with event: NSEvent) {}

    /// Gap clicks stop here too. Controls SwiftUI hit-tests first
    /// still receive their clicks; only unowned pixels reach this.
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let frameDefaultsKey = "keeper.floating.frame"
    static let legacyFrameDefaultsKey = "keeper.panel.frame"
    static let defaultSize = NSSize(width: 460, height: 520)
    static let minimumSize = NSSize(width: 400, height: 360)

    let panel: KeeperPanel
    private let defaults: UserDefaults
    let viewModel: ConversationViewModel
    private var lastHideTime: Date = .distantPast
    var onExpandRequested: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?

    init(
        defaults: UserDefaults = .standard,
        viewModel: ConversationViewModel? = nil,
        sightLimitsModel: WhatKeeperCannotSeeViewModel? = nil,
        chatSettingsStore: ChatSettingsStore? = nil,
        byokKeyStore: (any BYOKKeyStore)? = nil
    ) {
        self.defaults = defaults
        let resolvedViewModel = viewModel ?? ConversationViewModel()
        self.viewModel = resolvedViewModel

        let panel = KeeperPanel(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        // Invisible integrated window: background alpha 0.01, no
        // visible box. A clear background makes window server treat
        // gap pixels as outside, scroll falls to Chrome behind.
        // Capture alpha defines shape, scroll stays in Keeper.
        panel.backgroundColor = NSColor.black.withAlphaComponent(KeeperTheme.panelCaptureAlpha)
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.minSize = Self.minimumSize
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let rootView = ConversationView(
            model: resolvedViewModel,
            mode: .floating,
            onExpand: { [weak panel] in
                // wired after init
                NotificationCenter.default.post(name: .keeperExpandRequested, object: panel)
            },
            onOpenSettings: {
                NotificationCenter.default.post(name: .keeperOpenSettingsRequested, object: nil)
            }
        )
        let hostingView = HitOwningHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: Self.defaultSize)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 20
        hostingView.layer?.masksToBounds = true
        panel.contentView = hostingView

        self.panel = panel
        super.init()

        panel.delegate = self
        panel.onEscape = { [weak self] in
            self?.hidePanel()
        }

        NotificationCenter.default.addObserver(forName: .keeperExpandRequested, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.onExpandRequested?()
            }
        }
        NotificationCenter.default.addObserver(forName: .keeperOpenSettingsRequested, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.onOpenSettingsRequested?()
            }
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
        let screen = screenForFloatingChat(statusButton: statusButton) ?? NSScreen.main
        guard let screen else { return }
        let frame = screen.visibleFrame
        let inset: CGFloat = 20
        let x = frame.maxX - size.width - inset
        let y = frame.minY + inset
        let clampedX = min(max(x, frame.minX + 8), frame.maxX - size.width - 8)
        let clampedY = min(max(y, frame.minY + 8), frame.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: clampedX, y: clampedY))
    }

    private func screenForFloatingChat(statusButton: NSStatusBarButton?) -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return mouseScreen
        }
        if let buttonScreen = statusButton?.window?.screen {
            return buttonScreen
        }
        return NSScreen.main
    }

    private func restorePanelSize() {
        let raw = defaults.string(forKey: Self.frameDefaultsKey) ?? defaults.string(forKey: Self.legacyFrameDefaultsKey)
        guard let raw else { return }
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
