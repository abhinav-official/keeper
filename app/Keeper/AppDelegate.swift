import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var fileWatcherService: FileWatcherService?
    private var storeSink: SQLiteStoreSink?
    private let fallbackSink = InMemoryWatcherSink()

    private let preferences = PermissionPreferences()
    private let accessChecker = FullDiskAccessChecker()
    private var permissionWindowController: PermissionWindowController?
    private var sightLimitsViewModel: WhatKeeperCannotSeeViewModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let sightLimitsViewModel = WhatKeeperCannotSeeViewModel(
            preferences: preferences,
            checker: accessChecker,
            onPolicyChanged: { [weak self] in
                self?.restartWatcherForCurrentPolicy()
            },
            onRevocationDetected: { [weak self] in
                self?.handleRevocationIfNeeded()
            }
        )
        self.sightLimitsViewModel = sightLimitsViewModel

        let panelController = PanelController(sightLimitsModel: sightLimitsViewModel)
        let statusItemController = StatusItemController(panelController: panelController)
        self.panelController = panelController
        self.statusItemController = statusItemController

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )

        if !preferences.hasCompletedFirstRun {
            statusItemController.setPaused(true)
            showPermissionAsk()
        } else {
            applyCurrentPermissionStateAndStartIfAllowed()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileWatcherService?.stop()
        do {
            try storeSink?.close()
        } catch {
            NSLog("Keeper: failed to close SQLite store cleanly: \(error)")
        }
    }

    @objc private func appDidBecomeActive() {
        guard preferences.hasCompletedFirstRun else { return }
        if preferences.scopeMode == .fullDiskAccess {
            let result = accessChecker.check()
            if !result.isGranted {
                handleRevocationIfNeeded()
            } else if fileWatcherService == nil {
                startWatcherForCurrentPolicy()
                statusItemController?.setPaused(false)
            }
        }
        sightLimitsViewModel?.refresh()
    }

    private func showPermissionAsk() {
        let model = PermissionAskViewModel(preferences: preferences, checker: accessChecker) { [weak self] mode, picked in
            guard let self else { return }
            self.permissionWindowController?.close()
            self.permissionWindowController = nil
            self.preferences.scopeMode = mode
            self.preferences.pickedFolderPaths = picked
            self.preferences.hasCompletedFirstRun = true
            self.applyCurrentPermissionStateAndStartIfAllowed()
            self.sightLimitsViewModel?.refresh()
        }
        let controller = PermissionWindowController(model: model)
        permissionWindowController = controller
        controller.show()
    }

    private func applyCurrentPermissionStateAndStartIfAllowed() {
        switch preferences.scopeMode {
        case .fullDiskAccess:
            let granted = accessChecker.check().isGranted
            if granted {
                statusItemController?.setPaused(false)
                startWatcherForCurrentPolicy()
            } else {
                handleRevocationIfNeeded()
            }
        case .pickedFolders:
            statusItemController?.setPaused(false)
            startWatcherForCurrentPolicy()
        }
    }

    private func handleRevocationIfNeeded() {
        guard preferences.scopeMode == .fullDiskAccess else { return }
        let granted = accessChecker.check().isGranted
        guard !granted else { return }
        fileWatcherService?.stop()
        fileWatcherService = nil
        statusItemController?.setPaused(true)
        sightLimitsViewModel?.refresh()
    }

    private func restartWatcherForCurrentPolicy() {
        guard preferences.hasCompletedFirstRun else { return }
        if preferences.scopeMode == .fullDiskAccess {
            let granted = accessChecker.check().isGranted
            guard granted else {
                handleRevocationIfNeeded()
                return
            }
        }
        fileWatcherService?.stop()
        fileWatcherService = nil
        startWatcherForCurrentPolicy()
        statusItemController?.setPaused(false)
    }

    private func startWatcherForCurrentPolicy() {
        guard preferences.hasCompletedFirstRun else { return }
        if fileWatcherService != nil { return }

        let sink = ensureSink()
        let scope: WatchScope
        switch preferences.scopeMode {
        case .fullDiskAccess:
            scope = .levelB()
        case .pickedFolders:
            scope = .pickedFolders(preferences.pickedFolderPaths)
        }

        let policy = WatchPolicy(
            scopeMode: preferences.scopeMode,
            allowedRoots: scope.roots,
            pausedFolderPaths: preferences.pausedFolderPaths,
            excludedPaths: preferences.excludedPaths
        )

        let watcher = FileWatcherService(scope: scope, policy: policy, sink: sink, bundle: .main)
        fileWatcherService = watcher
        watcher.start()
    }

    private func ensureSink() -> WatcherEventSink {
        if let storeSink { return storeSink }
        do {
            let storeSink = try SQLiteStoreSink(paths: .default())
            self.storeSink = storeSink
            return storeSink
        } catch {
            NSLog("Keeper: failed to open SQLite store, using in-memory fallback: \(error)")
            return fallbackSink
        }
    }
}
