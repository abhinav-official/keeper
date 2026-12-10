import AppKit
import XCTest
@testable import Keeper

@MainActor
final class PanelControllerTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "PanelControllerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    func testPanelIsResizableFloatingPanel() {
        let controller = PanelController(defaults: makeDefaults())

        XCTAssertTrue(controller.panel is KeeperPanel)
        XCTAssertTrue(controller.panel.styleMask.contains(.resizable))
        XCTAssertTrue(controller.panel.isFloatingPanel)
        XCTAssertEqual(controller.panel.level, .floating)
    }

    func testPanelHasNoMainWindowChrome() {
        let controller = PanelController(defaults: makeDefaults())

        XCTAssertTrue(controller.panel.styleMask.contains(.borderless))
        XCTAssertFalse(controller.panel.styleMask.contains(.titled))
        XCTAssertFalse(controller.panel.isReleasedWhenClosed)
    }

    func testSavesAndRestoresPanelSize() {
        let defaults = makeDefaults()
        defaults.set("520,640", forKey: PanelController.frameDefaultsKey)

        let controller = PanelController(defaults: defaults)

        XCTAssertEqual(controller.panel.frame.size.width, 520, accuracy: 1)
        XCTAssertEqual(controller.panel.frame.size.height, 640, accuracy: 1)

        controller.panel.setFrame(NSRect(x: 0, y: 0, width: 480, height: 560), display: false)
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: controller.panel))

        XCTAssertEqual(defaults.string(forKey: PanelController.frameDefaultsKey), "480,560")
    }

    func testCloseOnEscape() {
        let controller = PanelController(defaults: makeDefaults())
        controller.showPanel(relativeTo: nil)
        XCTAssertTrue(controller.panel.isVisible)

        controller.handleEscape()

        XCTAssertFalse(controller.panel.isVisible)
    }

    func testCloseOnResignKey() {
        let controller = PanelController(defaults: makeDefaults())
        controller.showPanel(relativeTo: nil)
        XCTAssertTrue(controller.panel.isVisible)

        controller.handleResignKey()

        XCTAssertFalse(controller.panel.isVisible)
    }
}
