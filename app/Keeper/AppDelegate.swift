import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = PanelController()
        let statusItemController = StatusItemController(panelController: panelController)
        self.panelController = panelController
        self.statusItemController = statusItemController
    }
}
