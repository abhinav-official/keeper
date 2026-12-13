import AppKit
import SwiftUI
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

@MainActor
final class S17WindowModelTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "S17WindowModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testMiniPanelUsesHitOwningHostingView() {
        let controller = PanelController(defaults: makeDefaults(), viewModel: ConversationViewModel())
        XCTAssertTrue(controller.panel.contentView is HitOwningHostingView<ConversationView>)
    }

    func testHitOwningHostingViewClaimsTransparentAreaClicks() {
        let view = HitOwningHostingView(rootView: EmptyView())
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 500)

        let hit = view.hitTest(NSPoint(x: 20, y: 20))

        XCTAssertNotNil(hit, "Mini panel must own clicks inside its frame (no tap-through).")
        XCTAssertTrue(hit === view || hit?.isDescendant(of: view) == true)
    }

    func testHitOwningHostingViewRejectsOutsidePoints() {
        let view = HitOwningHostingView(rootView: EmptyView())
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 500)

        XCTAssertNil(view.hitTest(NSPoint(x: -1, y: 20)))
    }

    func testMiniToFullSwitchKeepsSharedState() {
        let vm = ConversationViewModel()
        let panel = PanelController(defaults: makeDefaults(), viewModel: vm)
        var expanded = false
        panel.onExpandRequested = { expanded = true }

        panel.showPanel(relativeTo: nil)
        vm.draft = "draft stays"
        let activeID = vm.activeConversationID

        NotificationCenter.default.post(name: .keeperExpandRequested, object: panel.panel)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(expanded)
        XCTAssertEqual(vm.draft, "draft stays")
        XCTAssertEqual(vm.activeConversationID, activeID)
        XCTAssertTrue(vm.messages.isEmpty, "Switch must not reset conversation state.")
    }

    func testFullToMiniSwitchShowsMiniAndHidesFullWithoutLosingState() {
        let vm = ConversationViewModel()
        let panel = PanelController(defaults: makeDefaults(), viewModel: vm)
        let window = ConversationWindowController(model: vm, onOpenSettings: {}, onShowMini: {})

        vm.draft = "still here"
        let activeID = vm.activeConversationID
        window.show()
        XCTAssertTrue(window.isVisible)

        window.close()
        panel.showPanel(relativeTo: nil)

        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(panel.panel.isVisible)
        XCTAssertEqual(vm.draft, "still here")
        XCTAssertEqual(vm.activeConversationID, activeID)
        XCTAssertTrue(panel.viewModel === vm)
    }

    func testFullToMiniCallbackCanBeWired() {
        var showMiniCalled = false
        let vm = ConversationViewModel()
        let controller = ConversationWindowController(model: vm, onOpenSettings: {}, onShowMini: {
            showMiniCalled = true
        })
        XCTAssertFalse(showMiniCalled)
        XCTAssertFalse(controller.isVisible)
        _ = vm
    }
}
