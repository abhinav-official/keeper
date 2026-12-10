import AppKit

final class StatusItemController {
    private let statusItem: NSStatusItem
    private let panelController: PanelController
    private(set) var isPaused: Bool = false

    init(panelController: PanelController) {
        self.panelController = panelController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            applyFace(to: button)
            button.toolTip = "Keeper"
            button.setAccessibilityLabel("Keeper")
            button.action = #selector(togglePanel(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        guard let button = statusItem.button else { return }
        applyFace(to: button)
        button.toolTip = paused ? "Keeper (paused)" : "Keeper"
    }

    private func applyFace(to button: NSStatusBarButton) {
        let image = OwlFace.menuBarImage(paused: isPaused)
        button.image = image
        button.contentTintColor = isPaused ? NSColor.secondaryLabelColor : nil
        button.alphaValue = isPaused ? 0.55 : 1.0
    }

    @objc private func togglePanel(_ sender: Any?) {
        panelController.togglePanel(relativeTo: statusItem.button)
    }
}
