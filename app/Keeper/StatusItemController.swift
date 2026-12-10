import AppKit

final class StatusItemController {
    private let statusItem: NSStatusItem
    private let panelController: PanelController

    init(panelController: PanelController) {
        self.panelController = panelController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = OwlFace.menuBarImage()
            button.image?.isTemplate = true
            button.toolTip = "Keeper"
            button.setAccessibilityLabel("Keeper")
            button.action = #selector(togglePanel(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func togglePanel(_ sender: Any?) {
        panelController.togglePanel(relativeTo: statusItem.button)
    }
}
