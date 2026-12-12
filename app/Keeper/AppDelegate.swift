import AppKit

@MainActor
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
    // S9: C is inactive by default. No fake approval/entitlement state.
    // Active level becomes C only when extension installed+approved+FDA+ES client started with no error.
    private let watchLevelStatus = WatchLevelStatus()

    // S5 index (background, never blocks watcher/UI)
    private var indexQueue: IndexQueue?
    private var indexer: Indexer?
    private var indexStore: IndexStore?
    private var embedder: EmbeddingProvider?

    // S8 git scan (metadata only, no diff text)
    private var gitScanQueue: GitScanQueue?
    private var gitStore: GitStore?

    // S6/S7 chat
    private var chatService: ChatService?
    private let chatSettingsStore = ChatSettingsStore()
    private let byokKeyStore = KeychainBYOKKeyStore()

    // S10b: local system snapshots (native, no shell-out, no cloud)
    private var systemSnapshotService: SystemSnapshotService?

    private var indexingPollTimer: DispatchSourceTimer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Don't run the full app shell when launched as a test host.
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || env["XCTestSessionIdentifier"] != nil
            || env.keys.contains(where: { $0.hasPrefix("XCTest") }) {
            return
        }

        let sightLimitsViewModel = WhatKeeperCannotSeeViewModel(
            preferences: preferences,
            checker: accessChecker,
            watchLevelStatus: watchLevelStatus,
            onPolicyChanged: { [weak self] in
                self?.restartWatcherForCurrentPolicy()
            },
            onRevocationDetected: { [weak self] in
                self?.handleRevocationIfNeeded()
            }
        )
        self.sightLimitsViewModel = sightLimitsViewModel

        let panelController = PanelController(
            defaults: .standard,
            viewModel: nil,
            sightLimitsModel: sightLimitsViewModel,
            chatSettingsStore: chatSettingsStore,
            byokKeyStore: byokKeyStore
        )
        let statusItemController = StatusItemController(panelController: panelController)
        panelController.viewModel.onAnsweringStateChanged = { [weak self, weak statusItemController] answering in
            statusItemController?.setAnswering(answering)
            self?.refreshFaceFromViewModel()
        }
        panelController.viewModel.onStateChanged = { [weak self] in
            self?.refreshFaceFromViewModel()
        }
        statusItemController.setLevelStatusLine(watchLevelStatus.statusLine)
        self.panelController = panelController
        self.statusItemController = statusItemController

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )

        startIndexingPollTimer()

        if !preferences.hasCompletedFirstRun {
            statusItemController.setHasCompletedFirstRun(false)
            statusItemController.setPaused(true)
            statusItemController.setAccessMissing(true)
            panelController.viewModel.setPauseBanner(.noFullDiskAccess)
            refreshFaceFromViewModel()
            refreshSnapshotPanelState()
            showPermissionAsk()
        } else {
            statusItemController.setHasCompletedFirstRun(true)
            applyCurrentPermissionStateAndStartIfAllowed()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        indexingPollTimer?.cancel()
        indexingPollTimer = nil
        fileWatcherService?.stop()
        indexQueue?.stop()
        gitScanQueue?.stop()
        systemSnapshotService?.stop()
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
                statusItemController?.setAccessMissing(false)
                panelController?.viewModel.setPauseBanner(nil)
                refreshFaceFromViewModel()
                updateSystemSnapshotCaptureForCurrentState()
            }
        }
        sightLimitsViewModel?.refresh()
        refreshIndexingState()
        refreshSnapshotPanelState()
    }

    private func showPermissionAsk() {
        let model = PermissionAskViewModel(preferences: preferences, checker: accessChecker) { [weak self] mode, picked in
            guard let self else { return }
            self.permissionWindowController?.close()
            self.permissionWindowController = nil
            self.preferences.scopeMode = mode
            self.preferences.pickedFolderPaths = picked
            self.preferences.hasCompletedFirstRun = true
            self.statusItemController?.setHasCompletedFirstRun(true)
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
                statusItemController?.setAccessMissing(false)
                panelController?.viewModel.setPauseBanner(nil)
                startWatcherForCurrentPolicy()
            } else {
                handleRevocationIfNeeded()
                return
            }
        case .pickedFolders:
            statusItemController?.setPaused(false)
            statusItemController?.setAccessMissing(false)
            if preferences.pickedFolderPaths.isEmpty {
                panelController?.viewModel.setPauseBanner(.noPickedFolders)
            } else {
                panelController?.viewModel.setPauseBanner(nil)
            }
            startWatcherForCurrentPolicy()
        }
        refreshFaceFromViewModel()
        updateSystemSnapshotCaptureForCurrentState()
    }

    private func handleRevocationIfNeeded() {
        guard preferences.scopeMode == .fullDiskAccess else { return }
        let granted = accessChecker.check().isGranted
        guard !granted else { return }
        fileWatcherService?.stop()
        fileWatcherService = nil
        systemSnapshotService?.stop()
        statusItemController?.setPaused(true)
        statusItemController?.setAccessMissing(true)
        statusItemController?.setIndexing(false)
        panelController?.viewModel.setIndexing(false)
        panelController?.viewModel.setPauseBanner(.noFullDiskAccess)
        refreshFaceFromViewModel()
        refreshSnapshotPanelState()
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
        statusItemController?.setAccessMissing(false)
        if preferences.scopeMode == .pickedFolders && preferences.pickedFolderPaths.isEmpty {
            panelController?.viewModel.setPauseBanner(.noPickedFolders)
        } else {
            panelController?.viewModel.setPauseBanner(nil)
        }
        refreshFaceFromViewModel()
        updateSystemSnapshotCaptureForCurrentState()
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

        let indexQueue = ensureIndexQueue(policy: policy)
        let gitScanQueue = ensureGitScanQueue()
        let effectiveSink: WatcherEventSink
        if let indexQueue {
            effectiveSink = IndexingEventSink(inner: sink, indexQueue: indexQueue, gitScanQueue: gitScanQueue)
        } else {
            effectiveSink = sink
        }

        let watcher = FileWatcherService(scope: scope, policy: policy, sink: effectiveSink, bundle: .main)
        fileWatcherService = watcher
        watcher.start()

        // Backfill from existing event paths (background, policy-filtered, no root walk).
        indexQueue?.backfillFromEvents()
        gitScanQueue?.backfillFromEvents()
        gitScanQueue?.scanAllowedRoots()
        refreshIndexingState()
    }

    private func startIndexingPollTimer() {
        indexingPollTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.refreshIndexingState()
        }
        indexingPollTimer = timer
        timer.resume()
    }

    private func refreshIndexingState() {
        let indexing = indexQueue?.isWorkInProgress ?? false
        statusItemController?.setIndexing(indexing)
        panelController?.viewModel.setIndexing(indexing)
    }

    private func refreshFaceFromViewModel() {
        guard let panelController, let statusItemController else { return }
        statusItemController.setLastResultKind(panelController.viewModel.lastKeeperMessageKind)
    }

    private func refreshSnapshotPanelState() {
        guard let panelController else { return }
        let isPaused = !preferences.hasCompletedFirstRun || (preferences.scopeMode == .fullDiskAccess && !accessChecker.check().isGranted)
        let service = systemSnapshotService
        let latest = service?.latestSnapshot()
        let saveFailed = service?.lastErrorMessage == "store_write_failed"
        panelController.viewModel.setSystemSnapshot(latest: latest, isPaused: isPaused, lastSaveFailed: saveFailed)
    }

    private func updateSystemSnapshotCaptureForCurrentState() {
        guard preferences.hasCompletedFirstRun else {
            systemSnapshotService?.stop()
            refreshSnapshotPanelState()
            return
        }
        let paused = (preferences.scopeMode == .fullDiskAccess && !accessChecker.check().isGranted)
        if paused {
            systemSnapshotService?.stop()
            refreshSnapshotPanelState()
            return
        }
        // Active (full access granted, or picked-folders mode). No FDA required for snapshots.
        _ = ensureSink()
        guard let service = ensureSystemSnapshotService() else {
            refreshSnapshotPanelState()
            return
        }
        service.startIfNeeded()
        refreshSnapshotPanelState()
    }

    private func ensureSystemSnapshotService() -> SystemSnapshotService? {
        if let systemSnapshotService { return systemSnapshotService }
        guard let sqliteSink = storeSink else { return nil }
        let service = SystemSnapshotService(store: sqliteSink.underlyingStore) { [weak self] in
            Task { @MainActor in
                self?.refreshSnapshotPanelState()
            }
        }
        systemSnapshotService = service
        return service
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

    private func ensureIndexQueue(policy: WatchPolicy) -> IndexQueue? {
        if let indexQueue { return indexQueue }
        guard let sqliteSink = storeSink else { return nil }
        let store = sqliteSink.underlyingStore
        let indexStore = IndexStore(store: store)
        let embedder = MiniLMEmbedder(bundle: .main)
        let noiseMatcher = loadNoiseMatcher()
        let storePaths = StorePaths.default()
        let policyProvider: () -> WatchPolicy = { [preferences] in
            let scope: WatchScope
            switch preferences.scopeMode {
            case .fullDiskAccess: scope = .levelB()
            case .pickedFolders: scope = .pickedFolders(preferences.pickedFolderPaths)
            }
            return WatchPolicy(
                scopeMode: preferences.scopeMode,
                allowedRoots: scope.roots,
                pausedFolderPaths: preferences.pausedFolderPaths,
                excludedPaths: preferences.excludedPaths
            )
        }
        let indexer = Indexer(indexStore: indexStore, embedder: embedder, noiseMatcher: noiseMatcher, storePaths: storePaths, watchPolicyProvider: policyProvider)
        let queue = IndexQueue(indexer: indexer, store: store, policyProvider: policyProvider)
        queue.start()
        self.indexStore = indexStore
        self.embedder = embedder
        self.indexer = indexer
        self.indexQueue = queue
        let gitStore = ensureGitStore()
        _ = ensureChatService(indexStore: indexStore, embedder: embedder, gitStore: gitStore, policyProvider: policyProvider)
        return queue
    }

    private func ensureChatService(indexStore: IndexStore, embedder: EmbeddingProvider, gitStore: GitStore?, policyProvider: @escaping () -> WatchPolicy) -> ChatService {
        if let chatService { return chatService }
        let snapshotStore: (any SystemSnapshotStoring)? = storeSink?.underlyingStore
        let retriever = HybridChunkRetriever(indexStore: indexStore, embedder: embedder, gitStore: gitStore, snapshotStore: snapshotStore)
        let keyStore = byokKeyStore
        let settingsStore = chatSettingsStore
        let byok = BYOKAnswerProvider(keyStore: keyStore, settingsProvider: { settingsStore.load() })
        let service = ChatService(
            settingsProvider: { settingsStore.load() },
            policyProvider: policyProvider,
            retriever: retriever,
            fmProvider: FoundationModelsAnswerProvider(),
            byokProvider: byok
        )
        self.chatService = service
        if let panelController {
            Task { @MainActor in
                panelController.viewModel.setChatService(service)
            }
        }
        return service
    }

    private func ensureGitStore() -> GitStore? {
        if let gitStore { return gitStore }
        guard let sqliteSink = storeSink else { return nil }
        let store = GitStore(store: sqliteSink.underlyingStore)
        self.gitStore = store
        return store
    }

    private func ensureGitScanQueue() -> GitScanQueue? {
        if let gitScanQueue { return gitScanQueue }
        guard let sqliteSink = storeSink else { return nil }
        let store = sqliteSink.underlyingStore
        let gitStore = ensureGitStore() ?? GitStore(store: store)
        let policyProvider: () -> WatchPolicy = { [preferences] in
            let scope: WatchScope
            switch preferences.scopeMode {
            case .fullDiskAccess: scope = .levelB()
            case .pickedFolders: scope = .pickedFolders(preferences.pickedFolderPaths)
            }
            return WatchPolicy(
                scopeMode: preferences.scopeMode,
                allowedRoots: scope.roots,
                pausedFolderPaths: preferences.pausedFolderPaths,
                excludedPaths: preferences.excludedPaths
            )
        }
        let coordinator = GitScanCoordinator(store: gitStore, policyProvider: policyProvider, storePaths: StorePaths.default())
        let queue = GitScanQueue(coordinator: coordinator, store: store)
        queue.start()
        self.gitScanQueue = queue
        return queue
    }

    private func loadNoiseMatcher() -> NoiseRuleMatcher {
        do {
            return NoiseRuleMatcher(rules: try NoiseRulesLoader.loadBundled(bundle: .main))
        } catch {
            return NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: []))
        }
    }
}
