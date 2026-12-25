import AppKit
import OpenGrammarCore

/// Finds what the mouse is on: the selected text, or else a single word.
enum WordFinder {
    /// Longer selections are for the panel.
    private static let limit = 300

    /// The app whose window would get a click at this point.
    static func app(at mouse: CGPoint) -> NSRunningApplication? {
        let number = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(max(0, number)))
        let owner = (list as? [[String: Any]])?.first?[kCGWindowOwnerPID as String] as? pid_t
        // Some windows belong to helpers without an interface of their own.
        return owner.flatMap(NSRunningApplication.init(processIdentifier:))
            ?? NSWorkspace.shared.frontmostApplication
    }

    /// - Parameters:
    ///   - mouse: in AppKit coordinates.
    ///   - isFirm: A firm press is never just a click, so links are looked up as well.
    static func find(
        at mouse: CGPoint, in app: NSRunningApplication, isFirm: Bool = false
    ) -> Selection? {
        // File names and Dock items are there to be dragged.
        guard !["com.apple.finder", "com.apple.dock"].contains(app.bundleIdentifier) else { return nil }
        let point = Screen.flip(CGRect(origin: mouse, size: .zero)).origin
        let focused = SelectionReader.focusedElement(in: app)
        guard let hit = AXElement.application(app.processIdentifier).element(at: point),
            !hit.isSecure
        else { return nil }
        let word = isFirm || !reactsToClicks(hit) ? word(at: point, in: hit) : nil
        // Text that is only read, such as in a preview, can be selected without the focus.
        for element in [focused, hit] {
            guard let selection = SelectionReader.selection(in: app, focused: element),
                selection.rect?.insetBy(dx: -3, dy: -3).contains(mouse) ?? (hit == element)
            else { continue }
            // A finger that slips while it presses marks a letter or two of the word.
            if let word, word.text.count > selection.text.count, word.text.contains(selection.text) {
                break
            }
            let isWritten = selection.text.contains(where: \.isLetter)
            return isWritten && selection.text.count <= limit ? selection : nil
        }
        guard let word else { return nil }
        return Selection(
            text: word.text, origin: .selection, context: word.sentence, isEditable: false,
            appName: app.localizedName, pid: app.processIdentifier, rect: Screen.flip(word.bounds))
    }

    /// Lets an app get its text ready ahead of the search.
    static func prepare(at mouse: CGPoint, in app: NSRunningApplication) {
        _ = SelectionReader.focusedElement(in: app)
        let point = Screen.flip(CGRect(origin: mouse, size: .zero)).origin
        _ = AXElement.application(app.processIdentifier).element(at: point)?.role
    }

    private typealias Word = (text: String, bounds: CGRect, sentence: String?)

    private static func word(at point: CGPoint, in element: AXElement) -> Word? {
        let roles = [kAXStaticTextRole, kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole]
        if let role = element.role, roles.contains(role), let text = element.value, !text.isBlank {
            let breaks = UncountedBreaks(element, text: text)
            func bounds(_ range: NSRange) -> CGRect? { element.bounds(for: breaks.fieldRange(for: range)) }
            func found(_ span: TextSpan) -> Word {
                let around = WebParagraph(around: element, text: text)
                var range = span.range
                range.location += around?.offset ?? 0
                return (span.text, bounds(span.range) ?? .zero,
                    SentenceSplitter.sentence(around: range, in: around?.text ?? text))
            }
            // The nearest character is found even far away from the text, and Chromium
            // always answers with the first one.
            if let position = element.position(at: point),
                let word = WordSplitter.word(at: breaks.textLocation(for: position), in: text)
                    .map(found), word.bounds.contains(point)
            {
                return word
            }
            if text.utf16.count <= 20_000,
                let word = word(at: point, in: WordSplitter.words(in: text)[...], bounds: bounds)
            {
                return found(word)
            }
        }
        return element.markerWord(at: point)
    }

    /// Asks for the frames of ever smaller parts of the text, until one word is left.
    static func word(
        at point: CGPoint, in words: ArraySlice<TextSpan>, bounds: (NSRange) -> CGRect?
    ) -> TextSpan? {
        guard let first = words.first, let last = words.last,
            bounds(NSUnionRange(first.range, last.range))?.contains(point) == true
        else { return nil }
        if words.count == 1 { return first }
        let middle = words.startIndex + words.count / 2
        return word(at: point, in: words[..<middle], bounds: bounds)
            ?? word(at: point, in: words[middle...], bounds: bounds)
    }

    /// Whether letting go of the mouse here does something, such as following a link.
    /// Posts and cards that are one big link are still there to be read.
    private static func reactsToClicks(_ element: AXElement) -> Bool {
        let controls = [
            kAXButtonRole, "AXLink", kAXMenuItemRole, kAXMenuBarItemRole, kAXMenuButtonRole,
            kAXPopUpButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXSliderRole, kAXToolbarRole,
        ]
        var current: AXElement? = element
        for level in 0..<6 {
            guard let node = current, let role = node.role else { return false }
            if controls.contains(role), role != "AXLink" || level < 2 { return true }
            if role == kAXWindowRole {
                return node.element(kAXTitleUIElementAttribute) == element
            }
            if [kAXScrollAreaRole, "AXWebArea"].contains(role) { return false }
            current = node.parent
        }
        return false
    }
}
