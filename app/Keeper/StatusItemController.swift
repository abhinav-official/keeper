import AppKit

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let panelController: PanelController

    private(set) var isPaused: Bool = false
    private(set) var isAccessMissing: Bool = false
    private(set) var hasCompletedFirstRun: Bool = true
    private(set) var isAnswering: Bool = false
    private(set) var isIndexing: Bool = false
    private(set) var lastResultKind: ConversationMessage.Kind?
    private(set) var levelStatusLine: String = "Watch level: Level B (FSEvents). Writing app name is not recorded at level B."

    private var faceState: KeeperFaceState = .idle
    private nonisolated(unsafe) var animationTimer: DispatchSourceTimer?
    private var animationFrame: Int = 0

    var onOpenWindow: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let menu = NSMenu()

    init(panelController: PanelController) {
        self.panelController = panelController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.action = #selector(statusItemClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        buildMenu()
        refresh()
    }


    func setPaused(_ paused: Bool) {
        isPaused = paused
        refresh()
    }

    func setAnswering(_ answering: Bool) {
        isAnswering = answering
        refresh()
    }

    func setIndexing(_ indexing: Bool) {
        guard indexing != isIndexing else { return }
        isIndexing = indexing
        refresh()
    }

    func setHasCompletedFirstRun(_ completed: Bool) {
        hasCompletedFirstRun = completed
        refresh()
    }

    func setAccessMissing(_ missing: Bool) {
        isAccessMissing = missing
        refresh()
    }

    func setLastResultKind(_ kind: ConversationMessage.Kind?) {
        lastResultKind = kind
        refresh()
    }

    func setLevelStatusLine(_ line: String) {
        levelStatusLine = line
        refresh()
    }

    func currentFaceState() -> KeeperFaceState { faceState }

    private func refresh() {
        let newState = KeeperFaceStateResolver.resolve(KeeperFaceInputs(
            hasCompletedFirstRun: hasCompletedFirstRun,
            isPaused: isPaused,
            isAccessMissing: isAccessMissing,
            isAnswering: isAnswering,
            isIndexing: isIndexing,
            lastResultKind: lastResultKind
        ))
        faceState = newState
        applyFace()
        updateAnimation(for: newState)
    }

    private func applyFace() {
        guard let button = statusItem.button else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let image = OwlFace.menuBarImage(for: faceState, reduceMotion: reduceMotion, frame: animationFrame)
        button.image = image
        // For template images (rest/working) let the system tint; for paused/error we drew fixed alpha/color.
        if image.isTemplate {
            button.contentTintColor = nil
            button.alphaValue = 1.0
        } else {
            // Dim/error images already carry their own look.
            button.contentTintColor = nil
            button.alphaValue = 1.0
        }
        let base = OwlFace.tooltipBase(for: faceState)
        button.toolTip = "\(base)\n\(levelStatusLine)"
        button.setAccessibilityLabel(OwlFace.accessibilityLabel(for: faceState))
    }

    private func updateAnimation(for state: KeeperFaceState) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldAnimate = state.isMotionEligible && !reduceMotion
        if shouldAnimate {
            if animationTimer == nil {
                startAnimation()
            }
        } else {
            stopAnimation(resetFrame: true)
        }
    }

    private func startAnimation() {
        stopAnimation(resetFrame: false)
        animationFrame = 0
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Small and slow motion: 700ms per frame (slow blink/bob).
        timer.schedule(deadline: .now() + .milliseconds(700), repeating: .milliseconds(700))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Stop if state no longer animatable (defensive).
                let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                guard self.faceState.isMotionEligible, !reduceMotion else {
                    self.stopAnimation(resetFrame: true)
                    self.applyFace()
                    return
                }
                self.animationFrame += 1
                self.applyFace()
            }
        }
        animationTimer = timer
        timer.resume()
    }

    private func stopAnimation(resetFrame: Bool) {
        animationTimer?.cancel()
        animationTimer = nil
        if resetFrame { animationFrame = 0 }
    }

    @objc private func togglePanel(_ sender: Any?) {
        panelController.togglePanel(relativeTo: statusItem.button)
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            panelController.togglePanel(relativeTo: statusItem.button)
            return
        }
        if event.type == .rightMouseUp {
            showMenu()
        } else {
            panelController.togglePanel(relativeTo: statusItem.button)
        }
    }

    private func buildMenu() {
        menu.removeAllItems()
        let openChat = NSMenuItem(title: "Open Keeper Chat", action: #selector(openChatAction), keyEquivalent: "")
        openChat.target = self
        menu.addItem(openChat)

        let openWindow = NSMenuItem(title: "Open Keeper Window", action: #selector(openWindowAction), keyEquivalent: "")
        openWindow.target = self
        menu.addItem(openWindow)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Keeper", action: #selector(quitAction), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // Detach menu so next left click toggles chat normally.
        DispatchQueue.main.async { [weak self] in
            self?.statusItem.menu = nil
        }
    }

    @objc private func openChatAction() {
        panelController.showPanel(relativeTo: statusItem.button)
    }

    @objc private func openWindowAction() {
        onOpenWindow?()
    }

    @objc private func openSettingsAction() {
        onOpenSettings?()
    }

    @objc private func quitAction() {
        onQuit?()
    }
}
