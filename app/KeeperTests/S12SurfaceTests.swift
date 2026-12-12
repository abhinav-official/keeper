import AppKit
import XCTest
@testable import Keeper

@MainActor
final class S12SurfaceTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "S12SurfaceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testFloatingAndFullShareSameConversationState() {
        let vm = ConversationViewModel()
        let panel = PanelController(defaults: makeDefaults(), viewModel: vm)
        let window = ConversationWindowController(model: panel.viewModel, onOpenSettings: {})

        // Same shared view-model instance is used by both surfaces.
        XCTAssertTrue(panel.viewModel === vm)
        _ = window

        vm.draft = "hello"
        vm.submitDraft()
        XCTAssertEqual(vm.messages.first?.text, "hello")
        XCTAssertEqual(panel.viewModel.messages.first?.text, "hello")
    }

    func testExpandCallbackFires() {
        let panel = PanelController(defaults: makeDefaults(), viewModel: ConversationViewModel())
        var expanded = false
        panel.onExpandRequested = { expanded = true }

        NotificationCenter.default.post(name: .keeperExpandRequested, object: panel.panel)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(expanded)
    }

    func testFloatingChatPositionsAtBottomCorner() {
        let panel = PanelController(defaults: makeDefaults(), viewModel: ConversationViewModel())
        panel.showPanel(relativeTo: nil)
        guard let screen = panel.panel.screen ?? NSScreen.main else {
            XCTFail("No screen")
            return
        }
        let frame = panel.panel.frame
        let visible = screen.visibleFrame
        // Bottom-right corner with inset.
        XCTAssertGreaterThan(frame.minX, visible.midX)
        XCTAssertLessThan(frame.minY, visible.midY)
        panel.hidePanel()
    }

    func testSettingsWindowControllerCreatesWindow() {
        let prefs = PermissionPreferences(defaults: makeDefaults())
        let sight = WhatKeeperCannotSeeViewModel(preferences: prefs, checker: FullDiskAccessChecker(), watchLevelStatus: WatchLevelStatus())
        let controller = SettingsWindowController(
            sightLimitsModel: sight,
            chatSettingsStore: ChatSettingsStore(defaults: makeDefaults()),
            byokKeyStore: InMemoryBYOKKeyStore(),
            preferences: prefs
        )
        // Should construct without crashing; showing is a smoke-level action.
        controller.show()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        // Close by ordering out not exposed; just ensure no crash.
        _ = controller
    }

    func testConversationViewModelCreatesAndSelectsConversations() throws {
        let store = try makeTempStore()
        let vm = ConversationViewModel()
        vm.attachConversationStore(store)
        XCTAssertNotNil(vm.activeConversationID)
        let first = vm.activeConversationID

        vm.createNewConversation()
        XCTAssertNotEqual(vm.activeConversationID, first)
        XCTAssertEqual(vm.messages.count, 0)

        let summaries = try store.fetchConversationSummaries(limit: 10)
        XCTAssertGreaterThanOrEqual(summaries.count, 2)
    }

    func testSharedStatePersistsAcrossCloseAndReopen() async {
        let service = BlockingAnswering()
        let vm = ConversationViewModel(chatService: service)
        let panel = PanelController(defaults: makeDefaults(), viewModel: vm)
        panel.showPanel(relativeTo: nil)
        vm.draft = "question"
        vm.submitDraft()
        XCTAssertTrue(vm.isAnswering)

        panel.hidePanel()
        XCTAssertFalse(panel.panel.isVisible)
        XCTAssertTrue(vm.isAnswering)

        service.resume(with: .failure(.noRecord))
        let deadline = Date().addingTimeInterval(2)
        while vm.isAnswering && Date() < deadline {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        panel.showPanel(relativeTo: nil)
        XCTAssertEqual(vm.messages.last?.kind, .noRecord)
    }

    private func makeTempStore() throws -> SQLiteStore {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keeper-s12-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        return store
    }
}

private final class BlockingAnswering: ChatAnswering, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result<ChatAnswer, ChatFailure>, Never>?
    private var pending: Result<ChatAnswer, ChatFailure>?

    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        lock.lock()
        if let pending { self.pending = nil; lock.unlock(); return pending }
        lock.unlock()
        return await withCheckedContinuation { cont in
            lock.lock()
            if let pending { self.pending = nil; lock.unlock(); cont.resume(returning: pending); return }
            continuation = cont
            lock.unlock()
        }
    }

    func resume(with result: Result<ChatAnswer, ChatFailure>) {
        lock.lock()
        if let cont = continuation { continuation = nil; lock.unlock(); cont.resume(returning: result) }
        else { pending = result; lock.unlock() }
    }
}
