import AppKit
import ApplicationServices
import OpenGrammarCore

/// Checks the text field the user is writing in and underlines mistakes in place.
///
/// Sentences are checked once and remembered, so only what is new goes to the model.
final class LiveController {
    /// Opens the panel for the whole field.
    var onOpenField: ((Selection) -> Void)?
    var isPanelOpen: () -> Bool = { false }

    private let overlay = UnderlineOverlay()
    private let card = IssueCard()
    private let badge = IssueBadge()

    private var isRunning = false
    private var app: NSRunningApplication?
    private var appElement: AXElement?
    private var observer: AXObserver?
    private var activation: (any NSObjectProtocol)?
    private var monitors: [Any] = []
    private var timer: Timer?

    private var field: AXElement?
    private var place: WritingPlace?
    private var text = ""
    private(set) var issues: [TextChange] = []
    private(set) var marks: [UnderlineOverlay.Mark] = []
    private var fieldFrame: CGRect = .zero
    /// The part of the text around the cursor that is looked at, and its sentences.
    private var window = NSRange(location: 0, length: 0)
    private var sentences: [TextSpan] = []
    /// Where two of the mistakes were when the lines were drawn, to notice scrolling.
    private var landmarks: [CGRect?] = []
    private var isObserving = false
    /// For fields that only know where the pieces of their text are.
    private var richText: RichText?
    private var breaks = UncountedBreaks()

    /// Selected while the mouse button is still down on a correction, to be quick when it
    /// comes up.
    private var target: (change: TextChange, selection: TextReplacer.Target)?
    /// The correction that is on its way into the text.
    private var applying: TextChange?

    private var known: [String: Correction] = [:]
    private var ignored: Set<String> = []
    private var checking: Task<Void, Never>?
    /// The sentence the model is looking at.
    private var inspected: (text: String, work: Task<Correction, any Error>)?
    private var pause: Task<Void, Never>?
    private var lastChange = ContinuousClock.now
    private var layout: Task<Void, Never>?
    private var hovering: Task<Void, Never>?
    private var hovered: TextChange? { didSet { overlay.highlight(hovered) } }
    private var looking: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var catchingUp: Task<Void, Never>?

    /// Longest text that is watched at all, and how far around the cursor it is checked.
    private static let maxLength = 40_000
    private static let reach = 3_000
    /// How long the user has to stop before the sentence at the cursor is checked, and before
    /// the word at the cursor counts as finished.
    private static let shortPause = Duration.milliseconds(300)
    private static let longPause = Duration.milliseconds(1200)

    init() {
        card.onPress = { [weak self] in self?.prepare($0) }
        card.onRelease = { [weak self] in self?.dropTarget() }
        card.onApply = { [weak self] in self?.apply($0) }
        card.onIgnore = { [weak self] change in
            self?.ignored.insert(Self.key(change))
            self?.refreshIssues()
        }
        card.onLearn = { [weak self] change in
            Preferences.shared.dictionary.add(change.original)
            self?.refreshIssues()
        }
        badge.onOpen = { [weak self] in self?.openField() }
    }

    // MARK: - Starting and stopping

    func start() {
        guard !isRunning else { return }
        isRunning = true
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.attachToFrontmost() }
        }
        let moved = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .scrollWheel, .leftMouseDown, .leftMouseDragged, .keyDown]
        ) { [weak self] event in self?.handle(event) }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.handle(event)
            return event
        }
        monitors = [moved, local].compactMap(\.self)
        // Some apps never announce changes, so look at the field now and then as well.
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer?.tolerance = 0.2
        attachToFrontmost()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        detach()
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        timer?.invalidate()
        timer = nil
    }

    /// After a change to the exclusions or the dictionary.
    func reconsider() {
        guard isRunning else { return }
        attachToFrontmost()
    }

    private func attachToFrontmost() {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            detach()
            return
        }
        detach()
        guard let front, let bundleID = front.bundleIdentifier,
            !Preferences.shared.liveExclusions.contains(bundleID)
        else { return }
        app = front
        let element = AXElement.application(front.processIdentifier)
        Electron.enableAccessibility(for: front, element: element)
        appElement = element
        observe()
        focusChanged()
    }

    private func detach() {
        leaveField()
        if let observer {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        isObserving = false
        appElement = nil
        app = nil
    }

    /// An app that is still starting may refuse, so this is tried again until it works.
    private func observe() {
        guard let app, let appElement, !isObserving else { return }
        var created = observer
        let status = created != nil ? .success : AXObserverCreate(
            app.processIdentifier,
            { _, _, notification, context in
                guard let context else { return }
                let name = notification as String
                let controller = Unmanaged<LiveController>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { controller.received(name) }
            }, &created)
        guard status == .success, let created else { return }
        if observer == nil {
            CFRunLoopAddSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        }
        observer = created
        let context = Unmanaged.passUnretained(self).toOpaque()
        isObserving = true
        for name in [
            kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
            kAXWindowMovedNotification, kAXWindowResizedNotification,
            kAXWindowMiniaturizedNotification,
        ] {
            let result = AXObserverAddNotification(
                created, appElement.ref, name as CFString, context)
            if result == .cannotComplete { isObserving = false }
        }
    }

    private func received(_ notification: String) {
        switch notification {
        case kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification:
            focusChanged()
        case kAXValueChangedNotification:
            textChanged()
        case kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification:
            leaveField()
        default:
            overlay.hide()
            scheduleLayout(after: 0.15)
        }
    }

    // MARK: - The field

    /// Whether the app must not be asked anything now. Makes up for it afterwards.
    private var hasToWait: Bool {
        guard TextReplacer.isPasting else { return false }
        if catchingUp == nil {
            catchingUp = Task {
                await TextReplacer.finishPasting()
                catchingUp = nil
                focusChanged()
                refresh()
                refreshIssues()
            }
        }
        return true
    }

    private func focusChanged() {
        guard !hasToWait, let app, let appElement else { return }
        Electron.enableAccessibility(for: app, element: appElement)
        let focused = appElement.element(kAXFocusedUIElementAttribute)
        if focused == field, field != nil { return }
        leaveField()
        guard let focused, focused.isEditableText else { return }
        let place = SelectionReader.place(of: app, element: focused)
        if let bundleID = app.bundleIdentifier, SelectionReader.browsers.contains(bundleID) {
            // The address bar is not a place to write.
            guard let host = place?.host, !Preferences.shared.liveExclusions.contains(host) else {
                return
            }
        }
        if focused.string(kAXSubroleAttribute) == kAXSearchFieldSubrole { return }
        watch(focused, in: place)
    }

    func watch(_ focused: AXElement, in place: WritingPlace?) {
        field = focused
        self.place = place
        if let observer {
            let context = Unmanaged.passUnretained(self).toOpaque()
            for name in [kAXValueChangedNotification, kAXUIElementDestroyedNotification] {
                AXObserverAddNotification(observer, focused.ref, name as CFString, context)
            }
        }
        textChanged()
    }

    #if DEBUG
    func stopWatching() { leaveField() }
    var shownCard: IssueCard { card }
    func showCard(of mark: UnderlineOverlay.Mark) { card.show(mark.change, below: mark.rect) }
    #endif

    private func leaveField() {
        if let observer, let field {
            for name in [kAXValueChangedNotification, kAXUIElementDestroyedNotification] {
                AXObserverRemoveNotification(observer, field.ref, name as CFString)
            }
        }
        dropTarget()
        applying = nil
        field = nil
        place = nil
        text = ""
        issues = []
        sentences = []
        window = NSRange(location: 0, length: 0)
        richText = nil
        breaks = UncountedBreaks()
        stopChecks()
        layout?.cancel()
        hideAll()
    }

    private func hideAll() {
        hovering?.cancel()
        hovered = nil
        marks = []
        landmarks = []
        overlay.hide()
        card.hide()
        badge.hide()
    }

    /// The panel takes the keyboard, so a click on the card would no longer reach the field.
    func dismissCard() {
        hovering?.cancel()
        hovered = nil
        card.hide()
    }

    private func poll() {
        guard !hasToWait, app != nil else { return }
        // Nobody is there: leave the other app alone.
        let idle = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard idle < 20 else { return }
        observe()
        // Also when a field is known: some apps forget to announce that it changed.
        focusChanged()
        refresh()
    }

    /// Looks at the field again.
    func refresh() {
        guard !hasToWait, let field else { return }
        if field.role == nil {
            leaveField()
            return
        }
        textChanged()
        followScrolling()
    }

    private func followScrolling() {
        guard !hasToWait, let field, !issues.isEmpty else { return }
        if field.visibleFrame != fieldFrame || findLandmarks(in: field) != landmarks {
            scheduleLayout(after: 0)
        }
    }

    private func findLandmarks(in field: AXElement) -> [CGRect?] {
        [marks.first?.change ?? issues.first, issues.last].map { change in
            change.flatMap { bounds(of: $0.range, in: field) }
        }
    }

    /// Looks for scrolling that sends no event of its own, at most a few times a second.
    private func lookSoon() {
        guard looking == nil, !issues.isEmpty else { return }
        looking = Task {
            try? await Task.sleep(for: .milliseconds(150))
            looking = nil
            followScrolling()
        }
    }

    /// Some apps announce a change late or not at all, so look right after a key press.
    private func readSoon() {
        guard reading == nil, field != nil else { return }
        reading = Task {
            try? await Task.sleep(for: .milliseconds(80))
            reading = nil
            textChanged()
        }
    }

    private func textChanged() {
        guard !hasToWait, let field else { return }
        // Asked first, as fetching a whole book on every key press would slow the app down.
        if let count = field.characterCount, count > Self.maxLength {
            stopChecking()
            return
        }
        guard let value = field.value else { return }
        let length = (value as NSString).length
        guard length <= Self.maxLength else {
            stopChecking()
            return
        }
        let isSame = value == text
        if !isSame { breaks = UncountedBreaks(field, text: value) }
        let cursor = self.cursor(in: field) ?? 0
        if isSame {
            // The cursor went to a part that has not been looked at.
            let isCovered = cursor >= window.location && cursor <= NSMaxRange(window)
            if isCovered { return }
        } else {
            text = value
            richText = nil
            lastChange = .now
            card.hide()
            hovered = nil
        }
        splitSentences(around: cursor)
        refreshIssues()
        scheduleCheck()
    }

    /// Where the cursor is in the text of the field.
    private func cursor(in field: AXElement) -> Int? {
        field.selectedRange.map { breaks.textLocation(for: $0.location) }
    }

    private func bounds(of range: NSRange, in field: AXElement) -> CGRect? {
        richText?.bounds(for: range) ?? field.bounds(for: breaks.fieldRange(for: range))
    }

    private func stopChecking() {
        guard !text.isEmpty else { return }
        text = ""
        issues = []
        sentences = []
        stopChecks()
        hideAll()
    }

    /// Splitting takes a while for long texts, so only what is near the cursor is split.
    private func splitSentences(around cursor: Int) {
        let source = text as NSString
        let start = max(0, min(cursor, source.length) - Self.reach)
        let end = min(source.length, cursor + Self.reach)
        window = source.paragraphRange(for: NSRange(location: start, length: max(0, end - start)))
        if window.length > Self.reach * 4 { window = NSRange(location: start, length: end - start) }
        sentences = SentenceSplitter.checkable(in: source.substring(with: window), cursor: nil).map {
            var span = $0
            span.range.location += window.location
            return span
        }
    }

    // MARK: - Checking

    private static func key(_ change: TextChange) -> String {
        "\(change.original)→\(change.replacement)"
    }

    /// Puts the remembered corrections where their sentences are now.
    private func refreshIssues() {
        guard !hasToWait else { return }
        let isCasual = place.map(Preferences.shared.tones.tone) == .casual
        let dictionary = Preferences.shared.dictionary
        let isWriting = lastChange.duration(to: .now) < Self.longPause
        let cursor = isWriting ? field.flatMap(self.cursor) : nil
        var found: [TextChange] = []
        for sentence in sentences {
            if let correction = known[sentence.text] {
                let relevant = LiveFilter.relevant(
                    correction.changes, in: sentence.text, isCasual: isCasual)
                found += LiveFilter.shifted(relevant, by: sentence.range.location)
            } else {
                // Still being written: keep what is underlined and unchanged.
                found += LiveFilter.surviving(issues, in: text).filter {
                    NSIntersectionRange($0.range, sentence.range) == $0.range
                }
            }
        }
        // Half a word is not a mistake yet.
        let unfinished = isLetter(before: cursor) ? cursor : nil
        issues = found.filter {
            NSMaxRange($0.range) != unfinished && $0 != applying && !ignored.contains(Self.key($0))
                && !dictionary.protects($0)
        }
        if issues.isEmpty {
            hideAll()
        } else {
            scheduleLayout(after: 0.04)
        }
    }

    private func isLetter(before cursor: Int?) -> Bool {
        let source = text as NSString
        guard let cursor, cursor > 0, cursor <= source.length else { return false }
        return Character(source.substring(with: source.rangeOfComposedCharacterSequence(at: cursor - 1)))
            .isLetter
    }

    /// Finished sentences are checked at once, also while the user goes on writing. The one at
    /// the cursor waits for a short pause.
    private func scheduleCheck() {
        // Only a check of a sentence that no longer exists is wasted.
        if let inspected, !sentences.contains(where: { $0.text == inspected.text }) {
            inspected.work.cancel()
        }
        startChecks()
        pause?.cancel()
        pause = Task {
            try? await Task.sleep(for: Self.shortPause)
            guard !Task.isCancelled else { return }
            startChecks()
            try? await Task.sleep(for: Self.longPause - Self.shortPause)
            // The word at the cursor counts now.
            if !Task.isCancelled { refreshIssues() }
        }
    }

    private func startChecks() {
        guard checking == nil else { return }
        checking = Task {
            await TextReplacer.finishPasting()
            while !Task.isCancelled, let sentence = nextSentence() {
                await check(sentence.text)
            }
            if !Task.isCancelled { checking = nil }
        }
    }

    private func stopChecks() {
        pause?.cancel()
        checking?.cancel()
        checking = nil
        inspected?.work.cancel()
        inspected = nil
    }

    /// The closest sentence to the cursor that has not been checked.
    private func nextSentence() -> TextSpan? {
        guard let field else { return nil }
        let cursor = cursor(in: field) ?? (text as NSString).length
        let isResting = lastChange.duration(to: .now) >= Self.shortPause
        return sentences
            .filter {
                known[$0.text] == nil
                    && (isResting || !SentenceSplitter.isBeingWritten($0, cursor: cursor))
            }
            .min { abs($0.range.location - cursor) < abs($1.range.location - cursor) }
    }

    private func check(_ sentence: String) async {
        let language = TextShape.language(
            of: sentence, expected: Preferences.shared.expectedLanguages)
        let start = ContinuousClock.now
        let work = Task { try await ModelManager.shared.check(sentence, language: language) }
        inspected = (sentence, work)
        let result = try? await work.value
        guard !Task.isCancelled else { return }
        inspected = nil
        if let result {
            if known.count > 600 { known.removeAll() }
            known[sentence] = result
            refreshIssues()
            Log.live.debug(
                """
                Checked \(sentence.count) characters in \(start.duration(to: .now) / .milliseconds(1), format: .fixed(precision: 0)) ms, \
                \(self.lastChange.duration(to: .now) / .milliseconds(1), format: .fixed(precision: 0)) ms after the last change
                """)
        } else if sentences.contains(where: { $0.text == sentence }) {
            // The panel needs the model, or it is not loaded yet. Try again later.
            try? await Task.sleep(for: .seconds(1))
        }
    }

    // MARK: - Drawing

    private func scheduleLayout(after delay: TimeInterval) {
        layout?.cancel()
        layout = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if !Task.isCancelled { drawMarks() }
        }
    }

    private func drawMarks() {
        guard !hasToWait else { return }
        guard let field, !issues.isEmpty, let visible = field.visibleFrame, visible.height > 4 else {
            hideAll()
            return
        }
        if richText == nil { richText = RichText(field, text: text) }
        fieldFrame = visible
        marks = findMarks(in: field, visible: visible)
        if marks.isEmpty, richText != nil {
            // The page may have made its text anew.
            richText = RichText(field, text: text)
            marks = findMarks(in: field, visible: visible)
        }
        landmarks = findLandmarks(in: field)
        overlay.show(marks, over: Screen.flip(visible))
        badge.show(count: issues.count, in: Screen.flip(visible))
    }

    private func findMarks(in field: AXElement, visible: CGRect) -> [UnderlineOverlay.Mark] {
        // Bounds come from the other app one by one. If it is slow, the rest has to wait.
        let clock = ContinuousClock()
        let limit = clock.now + .milliseconds(250)
        return issues.prefix(80).flatMap { change -> [UnderlineOverlay.Mark] in
            guard clock.now < limit else { return [] }
            return lines(of: change, in: field).compactMap { rect in
                let clipped = rect.intersection(visible.insetBy(dx: 0, dy: -2))
                guard !clipped.isNull, clipped.width > 1, clipped.height > rect.height * 0.6 else {
                    return nil
                }
                return UnderlineOverlay.Mark(rect: Screen.flip(rect), change: change)
            }
        }
    }

    /// One rectangle per word, as a correction can run over the end of a line.
    private func lines(of change: TextChange, in field: AXElement) -> [CGRect] {
        guard change.original.contains(where: \.isWhitespace) else {
            return bounds(of: change.range, in: field).map { [$0] } ?? []
        }
        var rects: [CGRect] = []
        let source = change.original as NSString
        source.enumerateSubstrings(
            in: NSRange(location: 0, length: source.length), options: .byWords
        ) { _, range, _, _ in
            let absolute = NSRange(
                location: change.range.location + range.location, length: range.length)
            guard let rect = self.bounds(of: absolute, in: field) else { return }
            if let last = rects.last, abs(last.midY - rect.midY) < rect.height / 2 {
                rects[rects.count - 1] = last.union(rect)
            } else {
                rects.append(rect)
            }
        }
        return rects
    }

    // MARK: - Mouse

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .scrollWheel:
            guard !issues.isEmpty else { return }
            overlay.hide()
            card.hide()
            hovered = nil
            scheduleLayout(after: 0.18)
        case .leftMouseDown:
            dismissCard()
        case .leftMouseDragged, .keyDown:
            if event.type == .keyDown { readSoon() }
            // The scroll bar, Page Down and the arrow keys move the text without a wheel.
            lookSoon()
        default:
            mouseMoved()
        }
    }

    private func mouseMoved() {
        guard !marks.isEmpty || card.isVisible, !isPanelOpen() else { return }
        let mouse = NSEvent.mouseLocation
        let mark = marks.first { $0.rect.insetBy(dx: -2, dy: -3).contains(mouse) }
        if let mark {
            guard hovered != mark.change else { return }
            hovering?.cancel()
            hovered = mark.change
            hovering = Task {
                try? await Task.sleep(for: .milliseconds(card.isVisible ? 60 : 220))
                if !Task.isCancelled { card.show(mark.change, below: mark.rect) }
            }
        } else if hovered != nil, !card.contains(mouse) {
            hovering?.cancel()
            hovered = nil
            hovering = Task {
                // Time to move from the word to the card.
                try? await Task.sleep(for: .milliseconds(280))
                if !Task.isCancelled, !card.contains(NSEvent.mouseLocation) { card.hide() }
            }
        } else if card.contains(mouse) {
            hovering?.cancel()
        } else if card.isVisible, hovering == nil || hovering?.isCancelled == true {
            hovering = Task {
                try? await Task.sleep(for: .milliseconds(280))
                if !Task.isCancelled, !card.contains(NSEvent.mouseLocation) { card.hide() }
            }
        }
    }

    // MARK: - Acting

    /// The mouse button went down on a correction.
    func prepare(_ change: TextChange) {
        guard let field, target == nil, issues.contains(change) else { return }
        target = TextReplacer.select(
            breaks.fieldRange(for: change.range), expecting: change.original, in: field
        ).map { (change, $0) }
    }

    /// The mouse button came up somewhere else.
    func dropTarget() {
        if let target { TextReplacer.release(target.selection) }
        target = nil
    }

    func apply(_ change: TextChange) {
        guard let field, issues.contains(change) else { return dropTarget() }
        let start = ContinuousClock.now
        if target?.change != change { dropTarget() }
        let selection = target?.selection
        target = nil
        dismissCard()
        let before = selection.map(\.before) ?? field.selectedRange
        let range = breaks.fieldRange(for: change.range)
        applying = change
        removeMark(of: change)
        Task {
            let outcome = if let selection {
                await TextReplacer.replace(selection, with: change.replacement)
            } else {
                await TextReplacer.replace(
                    range, expecting: change.original, with: change.replacement, in: field)
            }
            if outcome == .replaced {
                await returnCursor(
                    to: before, after: range, length: change.replacement.utf16.count, in: field)
            }
            if applying == change { applying = nil }
            guard outcome == .replaced else {
                refreshIssues()
                Toast.show(String(localized: "Copied. Paste it with ⌘V."))
                return
            }
            textChanged()
            Log.live.info(
                "Corrected in \(self.app?.bundleIdentifier ?? "an app", privacy: .public) after \(start.duration(to: .now) / .milliseconds(1), format: .fixed(precision: 0)) ms")
        }
    }

    /// The click has been understood, also when the app takes a moment to change its text.
    private func removeMark(of change: TextChange) {
        layout?.cancel()
        issues.removeAll { $0 == change }
        marks.removeAll { $0.change == change }
        guard !issues.isEmpty else { return hideAll() }
        overlay.show(marks, over: Screen.flip(fieldFrame))
        badge.show(count: issues.count, in: Screen.flip(fieldFrame))
    }

    /// Puts the cursor back where the user was writing, unless it has already moved on.
    private func returnCursor(
        to before: NSRange?, after range: NSRange, length: Int, in field: AXElement
    ) async {
        let landed = NSRange(location: range.location + length, length: 0)
        for _ in 0..<75 {
            if field.selectedRange == landed { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        // The other lines have moved with the text.
        textChanged()
        guard var before, field.selectedRange == landed else { return }
        if before.location >= NSMaxRange(range) {
            before.location += length - range.length
        } else if NSMaxRange(before) > range.location {
            return
        }
        field.setRange(kAXSelectedTextRangeAttribute, before)
    }

    private func openField() {
        guard let app, let field, let value = field.value,
            let selection = SelectionReader.field(
                field, value: value, cursor: cursor(in: field) ?? 0, app: app)
        else { return }
        onOpenField?(selection)
    }
}
