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

    func testPanelIsTranslucentFloatingSurface() {
        let controller = PanelController(defaults: makeDefaults())

        XCTAssertFalse(controller.panel.isOpaque)
        // One shade only (SwiftUI rounded fill), owner range 0.1 to 0.2.
        // Panel/layer clear so three shades never stack to ~0.39.
        XCTAssertTrue((0.1...0.2).contains(KeeperTheme.panelShadeOpacity))
        XCTAssertEqual(controller.panel.backgroundColor.alphaComponent, KeeperTheme.panelCaptureAlpha, accuracy: 0.001)
        let layer = controller.panel.contentView?.layer
        XCTAssertEqual(layer?.cornerRadius, 20)
        XCTAssertEqual(layer?.masksToBounds, true)
        XCTAssertFalse(controller.panel.hasShadow)
        XCTAssertEqual(controller.panel.level, .floating)
    }

    func testScrollInPanelGapsSwallowedNotForwarded() throws {
        // Regression: scroll between cards scrolled Chrome behind.
        // A spy next responder catches any forwarded scrollWheel.
        let controller = PanelController(defaults: makeDefaults())
        let content = try XCTUnwrap(controller.panel.contentView)
        let spy = ScrollSpyView()
        content.nextResponder = spy
        controller.panel.nextResponder = spy
        let cg = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line,
            wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0))
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        content.scrollWheel(with: event)
        controller.panel.scrollWheel(with: event)
        XCTAssertEqual(spy.scrollCount, 0,
                       "gap scroll must stop in Keeper, never chain behind")
    }

    func testOutsidePanelNotCaptured() {
        // Outside the panel Keeper owns nothing: Chrome scrolls normally.
        let controller = PanelController(defaults: makeDefaults())
        let content = controller.panel.contentView
        XCTAssertNil(content?.hitTest(NSPoint(x: -10, y: -10)))
        XCTAssertNil(content?.hitTest(NSPoint(x: 10_000, y: 10_000)))
    }

    func testPanelKeyboardEscapeAndKey() {
        let controller = PanelController(defaults: makeDefaults())
        XCTAssertTrue(controller.panel.canBecomeKey)
        controller.showPanel(relativeTo: nil)
        XCTAssertTrue(controller.panel.isVisible)
        controller.panel.cancelOperation(nil)  // Escape key path
        XCTAssertFalse(controller.panel.isVisible)
    }

    func testPanelOwnsHitTestInGaps() {
        let controller = PanelController(defaults: makeDefaults())
        let content = controller.panel.contentView
        XCTAssertNotNil(content)
        // Corners and gaps between cards still hit Keeper, not behind.
        for point in [NSPoint(x: 2, y: 2),
                      NSPoint(x: 230, y: 260),
                      NSPoint(x: 458, y: 518)] {
            XCTAssertNotNil(content?.hitTest(point), "gap at \(point) must hit panel")
        }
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

    func testRestoresLegacyPanelSizeKey() {
        let defaults = makeDefaults()
        defaults.set("500,600", forKey: PanelController.legacyFrameDefaultsKey)

        let controller = PanelController(defaults: defaults)

        XCTAssertEqual(controller.panel.frame.size.width, 500, accuracy: 1)
        XCTAssertEqual(controller.panel.frame.size.height, 600, accuracy: 1)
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

    func testInFlightAnswerIsNotLostWhenPanelCloses() async {
        let service = BlockingPanelChatAnswering()
        let viewModel = ConversationViewModel(chatService: service)
        let controller = PanelController(defaults: makeDefaults(), viewModel: viewModel)
        controller.showPanel(relativeTo: nil)

        viewModel.draft = "What changed?"
        viewModel.submitDraft()
        XCTAssertTrue(viewModel.isAnswering)

        controller.handleEscape()
        XCTAssertFalse(controller.panel.isVisible)
        XCTAssertTrue(viewModel.isAnswering)
        XCTAssertEqual(viewModel.messages.count, 1)

        service.resume(with: .success(ChatAnswer(text: "Answer [cite: /tmp/a.md | 2026-12-10 10:00]", citations: [Citation(path: "/tmp/a.md", eventDate: nil, eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "x")], route: .foundationModels)))
        let deadline = Date().addingTimeInterval(2)
        while viewModel.isAnswering && Date() < deadline {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertFalse(viewModel.isAnswering)
        XCTAssertEqual(viewModel.messages.last?.role, .keeper)
        XCTAssertEqual(viewModel.messages.last?.citations.count, 1)

        controller.showPanel(relativeTo: nil)
        XCTAssertTrue(controller.panel.isVisible)
        XCTAssertEqual(viewModel.messages.count, 2)
    }
}

private final class ScrollSpyView: NSView {
    var scrollCount = 0
    override func scrollWheel(with event: NSEvent) { scrollCount += 1 }
}

private final class BlockingPanelChatAnswering: ChatAnswering, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result<ChatAnswer, ChatFailure>, Never>?
    private var pendingResult: Result<ChatAnswer, ChatFailure>?

    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        lock.lock()
        if let pending = pendingResult {
            pendingResult = nil
            lock.unlock()
            return pending
        }
        lock.unlock()
        return await withCheckedContinuation { cont in
            lock.lock()
            if let pending = pendingResult {
                pendingResult = nil
                continuation = nil
                lock.unlock()
                cont.resume(returning: pending)
            } else {
                continuation = cont
                lock.unlock()
            }
        }
    }

    func resume(with result: Result<ChatAnswer, ChatFailure>) {
        lock.lock()
        if let cont = continuation {
            continuation = nil
            lock.unlock()
            cont.resume(returning: result)
        } else {
            pendingResult = result
            lock.unlock()
        }
    }
}
