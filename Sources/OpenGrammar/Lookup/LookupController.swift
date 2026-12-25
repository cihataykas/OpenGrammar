import AppKit
import OpenGrammarCore

/// Explains a word when the mouse button is held still on it or the trackpad is pressed
/// firmly, as the dictionary of macOS does.
final class LookupController {
    let model = PanelModel()
    var onShow: (() -> Void)?
    /// Whether something else is open, in which case nothing is looked up.
    var isBusy: () -> Bool = { false }
    /// The app under the mouse, which is not always the one in front.
    var app: (CGPoint) -> NSRunningApplication? = { WordFinder.app(at: $0) }
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private(set) var isOpen = false

    /// Shows which word the card is about.
    let highlight = WordHighlight()

    private let panel = FloatingPanel(takesKeyboard: false)
    private let firmPress = FirmPress()
    private var monitor: Any?
    private var activation: (any NSObjectProtocol)?
    private var placement = Placement(anchor: .zero)
    private var looking: Task<Void, Never>?
    /// Where the button went down, until it is released or moved away.
    private var pressedAt: CGPoint?
    /// The press was long or firm enough. Releasing the button changes nothing any more.
    private var isMeant = false

    /// Longer than a click or the start of a drag.
    private static let delay = Duration.milliseconds(400)
    /// Web pages make their text readable only when first asked, which takes a moment.
    private static let headStart = Duration.milliseconds(250)
    private static let patience = Duration.milliseconds(2500)
    /// A finger never is completely still, and slips further when it presses firmly.
    private static let tolerance: CGFloat = 6
    private static let firmTolerance: CGFloat = 20

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [
                .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .keyDown, .scrollWheel,
            ]
        ) { [weak self] in self?.handle($0, at: NSEvent.mouseLocation) }
        firmPress.onPress = { [weak self] in
            guard let self, pressedAt != nil, !isOpen else { return }
            // While macOS opens its own dictionary on a firm press, two would cover each other.
            if AppleLookUp.isOn { close() } else { pressFirmly() }
        }
        firmPress.start()
        // Browsers need seconds for their first answer, so ask them when they come to the front.
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appChanged(to: NSWorkspace.shared.frontmostApplication) }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        firmPress.stop()
        activation.map(NSWorkspace.shared.notificationCenter.removeObserver)
        activation = nil
        close()
    }

    func appChanged(to app: NSRunningApplication?) {
        guard let app else { return }
        // Pressing on a window in the back brings its app to the front as well.
        if isOpen, app.processIdentifier != model.selection?.pid { close() }
        _ = SelectionReader.focusedElement(in: app)
    }

    func handle(_ event: NSEvent, at mouse: CGPoint) {
        switch event.type {
        case .leftMouseDown:
            close()
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard flags.isEmpty else { return }
            pressedAt = mouse
            isMeant = false
            firmPress.isListening = true
            looking = Task {
                try? await Task.sleep(for: Self.delay - Self.headStart)
                guard !Task.isCancelled, !isBusy() else { return }
                if let app = app(mouse) { WordFinder.prepare(at: mouse, in: app) }
                try? await Task.sleep(for: Self.headStart)
                await look(at: mouse, isFirm: false)
            }
        case .leftMouseDragged:
            guard let pressedAt else { return }
            let distance = hypot(mouse.x - pressedAt.x, mouse.y - pressedAt.y)
            if distance > Self.firmTolerance {
                close()
            } else if distance > Self.tolerance, !isMeant {
                looking?.cancel()
            }
        case .leftMouseUp:
            pressedAt = nil
            firmPress.isListening = false
            if !isMeant { looking?.cancel() }
        case .scrollWheel:
            // Fingers that only rest on the trackpad send events as well.
            if event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 { close() }
        default:
            close()
        }
    }

    /// The second, deeper click of a trackpad. There is no need to wait after it.
    func pressFirmly() {
        guard let place = pressedAt, !isOpen else { return }
        pressedAt = nil
        looking?.cancel()
        looking = Task { await look(at: place, isFirm: true) }
    }

    private func look(at place: CGPoint, isFirm: Bool) async {
        await TextReplacer.finishPasting()
        guard !Task.isCancelled else { return }
        isMeant = true
        let clock = ContinuousClock()
        let start = clock.now
        let app = app(place)
        var tries = 0
        repeat {
            tries += 1
            let mouse = pointer()
            guard !Task.isCancelled, !isBusy(),
                hypot(mouse.x - place.x, mouse.y - place.y) < Self.firmTolerance * 2
            else { return }
            if let app, let found = WordFinder.find(at: place, in: app, isFirm: isFirm) {
                show(found)
                break
            }
            try? await Task.sleep(for: .milliseconds(150))
        } while clock.now - start < Self.patience
        Log.lookup.info(
            "\(isFirm ? "Firm" : "Long", privacy: .public) press in \(app?.bundleIdentifier ?? "no app", privacy: .public): \(self.isOpen ? "word" : "nothing", privacy: .public) after \((clock.now - start) / .milliseconds(1), format: .fixed(precision: 0), privacy: .public) ms, \(tries, privacy: .public) tries")
    }

    func show(_ found: Selection) {
        onShow?()
        isOpen = true
        placement = Placement(nextTo: found.rect)
        // What the user has selected is marked already.
        if found.element == nil, let word = found.rect { highlight.show(over: word) }
        model.open(found, action: .explain(in: Preferences.shared.nativeLanguage))
        panel.host(LookupCard(model: model) { [weak self] in self?.resize(to: $0) })
        let width = LookupCard.width + Style.shadowMargin * 2
        panel.setFrame(placement.frame(for: CGSize(width: width, height: 200)), display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.fadeIn()
    }

    func close() {
        looking?.cancel()
        pressedAt = nil
        isOpen = false
        highlight.hide()
        guard panel.isVisible else { return }
        panel.fadeOut { [weak self] in
            guard let self, !self.isOpen, !self.panel.isVisible else { return }
            self.model.reset()
        }
    }

    private func resize(to size: CGSize) {
        guard placement.resize(to: size, room: 220) else { return }
        panel.setFrame(placement.frame(for: size), display: true)
    }
}
