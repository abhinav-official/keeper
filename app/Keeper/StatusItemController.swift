import AppKit

@MainActor
final class StatusItemController {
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

    init(panelController: PanelController) {
        self.panelController = panelController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.action = #selector(togglePanel(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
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
}
