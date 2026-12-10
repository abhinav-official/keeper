import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var fileWatcherService: FileWatcherService?
    private var storeSink: SQLiteStoreSink?
    private let fallbackSink = InMemoryWatcherSink()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = PanelController()
        let statusItemController = StatusItemController(panelController: panelController)
        self.panelController = panelController
        self.statusItemController = statusItemController

        let sink: WatcherEventSink
        do {
            let storeSink = try SQLiteStoreSink(paths: .default())
            self.storeSink = storeSink
            sink = storeSink
        } catch {
            NSLog("Keeper: failed to open SQLite store, using in-memory fallback: \(error)")
            sink = fallbackSink
        }

        let watcher = FileWatcherService(sink: sink, bundle: .main)
        self.fileWatcherService = watcher
        watcher.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileWatcherService?.stop()
        do {
            try storeSink?.close()
        } catch {
            NSLog("Keeper: failed to close SQLite store cleanly: \(error)")
        }
    }
}
