import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var fileWatcherService: FileWatcherService?
    private let watcherSink = InMemoryWatcherSink()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = PanelController()
        let statusItemController = StatusItemController(panelController: panelController)
        self.panelController = panelController
        self.statusItemController = statusItemController

        let watcher = FileWatcherService(sink: watcherSink, bundle: .main)
        self.fileWatcherService = watcher
        watcher.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileWatcherService?.stop()
    }
}
