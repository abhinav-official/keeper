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

    func testBoundaryHitTestEdgesOwlGapAndOutside() {
        // RA v0.3.2: owl outside window, frame invisible. Every pixel
        // inside the frame is Keeper's, edges and owl gap included.
        // One point outside, Keeper owns nothing.
        let controller = PanelController(defaults: makeDefaults())
        let content = controller.panel.contentView
        let w = PanelController.defaultSize.width
        let h = PanelController.defaultSize.height
        let inside = [
            NSPoint(x: 0.5, y: 0.5),                 // bottom-left corner
            NSPoint(x: w - 0.5, y: 0.5),             // bottom-right
            NSPoint(x: 0.5, y: h - 0.5),             // top-left
            NSPoint(x: w - 0.5, y: h - 0.5),         // top-right
            NSPoint(x: 30, y: 30),                   // owl column
            NSPoint(x: 62, y: 200),                  // gap owl to chat
            NSPoint(x: w / 2, y: h - 2),             // top edge strip
            NSPoint(x: 2, y: h / 2),                 // left edge strip
        ]
        for point in inside {
            XCTAssertNotNil(content?.hitTest(point),
                            "inside point \(point) must hit Keeper")
        }
        let outside = [
            NSPoint(x: -0.5, y: h / 2),
            NSPoint(x: w + 0.5, y: h / 2),
            NSPoint(x: w / 2, y: -0.5),
            NSPoint(x: w / 2, y: h + 0.5),
        ]
        for point in outside {
            XCTAssertNil(content?.hitTest(point),
                         "outside point \(point) must pass through")
        }
        XCTAssertTrue(content?.acceptsFirstMouse(for: nil) ?? false)
    }

    func testGapClicksSwallowedNotForwarded() throws {
        // Click counterpart of the scroll spy: gap mouse events stop
        // at hosting view and panel, never chain to a next responder.
        let controller = PanelController(defaults: makeDefaults())
        let content = try XCTUnwrap(controller.panel.contentView)
        let spy = ClickSpyView()
        content.nextResponder = spy
        controller.panel.nextResponder = spy
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp, .rightMouseDown] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 62, y: 200),
                modifierFlags: [], timestamp: 0,
                windowNumber: controller.panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            content.mouseDown(with: event)
            content.mouseUp(with: event)
            content.rightMouseDown(with: event)
            controller.panel.mouseDown(with: event)
            controller.panel.mouseUp(with: event)
            controller.panel.rightMouseDown(with: event)
        }
        XCTAssertEqual(spy.clickCount, 0,
                       "gap clicks must stop in Keeper, never chain behind")
    }

    func testVoiceOverTreeHasControlsNoOwl() throws {
        // Owl is decoration outside the window: hidden from VoiceOver.
        // Real controls keep labels. Tree read from the live panel.
        let controller = PanelController(defaults: makeDefaults())
        controller.showPanel(relativeTo: nil)
        defer { controller.hidePanel() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        var labels: [String] = []
        func walk(_ element: Any, depth: Int) {
            guard depth < 14 else { return }
            if let obj = element as? NSObject {
                if let label = obj.value(forKey: "accessibilityLabel") as? String,
                   !label.isEmpty {
                    labels.append(label)
                }
                if let children = obj.value(forKey: "accessibilityChildren") as? [Any] {
                    for child in children { walk(child, depth: depth + 1) }
                }
            }
        }
        if let content = controller.panel.contentView { walk(content, depth: 0) }
        XCTAssertTrue(labels.contains("Settings"), "labels: \(labels)")
        XCTAssertTrue(labels.contains("Open full window"), "labels: \(labels)")
        XCTAssertFalse(labels.contains { $0.lowercased().contains("owl") },
                       "owl must stay hidden, labels: \(labels)")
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

private final class ClickSpyView: NSView {
    var clickCount = 0
    override func mouseDown(with event: NSEvent) { clickCount += 1 }
    override func mouseUp(with event: NSEvent) { clickCount += 1 }
    override func rightMouseDown(with event: NSEvent) { clickCount += 1 }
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
