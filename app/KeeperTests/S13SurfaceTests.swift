import AppKit
import SwiftUI
import XCTest
@testable import Keeper

@MainActor
final class S13SurfaceTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "S13SurfaceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testAppDelegateDoesNotTerminateAfterLastWindowClosed() {
        let appDelegate = AppDelegate()
        XCTAssertFalse(appDelegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    func testAppDelegateReopenHandlerReturnsTrue() {
        let appDelegate = AppDelegate()
        // No windows wired up; should still return true and not crash.
        XCTAssertTrue(appDelegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        XCTAssertTrue(appDelegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true))
    }

    func testConversationWindowControllerShowHideLeavesControllerUsable() {
        let vm = ConversationViewModel()
        let controller = ConversationWindowController(model: vm, onOpenSettings: {})

        controller.show()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(controller.isVisible)

        controller.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertFalse(controller.isVisible)

        // Reopen after close (Dock click path) should work.
        controller.show()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(controller.isVisible)
        controller.close()
    }

    func testSettingsWindowUsesHostingController() {
        let prefs = PermissionPreferences(defaults: makeDefaults())
        let sight = WhatKeeperCannotSeeViewModel(
            preferences: prefs,
            checker: FullDiskAccessChecker(),
            watchLevelStatus: WatchLevelStatus()
        )
        let controller = SettingsWindowController(
            sightLimitsModel: sight,
            chatSettingsStore: ChatSettingsStore(defaults: makeDefaults()),
            byokKeyStore: InMemoryBYOKKeyStore(),
            preferences: prefs
        )
        XCTAssertNotNil(controller.hostedContentViewController)
        XCTAssertTrue(controller.hostedContentViewController is NSHostingController<SettingsView>)
    }

    func testFloatingPanelAndFullWindowShareSameViewModel() {
        let vm = ConversationViewModel()
        let panel = PanelController(defaults: makeDefaults(), viewModel: vm)
        let window = ConversationWindowController(model: vm, onOpenSettings: {})
        XCTAssertTrue(panel.viewModel === vm)
        _ = window
    }
}
