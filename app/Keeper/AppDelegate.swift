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
        panelController.viewModel.onAnsweringStateChanged = { [weak statusItemController] answering in
            statusItemController?.setAnswering(answering)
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

        if !preferences.hasCompletedFirstRun {
            statusItemController.setPaused(true)
            showPermissionAsk()
        } else {
            applyCurrentPermissionStateAndStartIfAllowed()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileWatcherService?.stop()
        indexQueue?.stop()
        gitScanQueue?.stop()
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
        let retriever = HybridChunkRetriever(indexStore: indexStore, embedder: embedder, gitStore: gitStore)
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
