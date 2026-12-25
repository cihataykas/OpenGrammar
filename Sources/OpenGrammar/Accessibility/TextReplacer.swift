import AppKit
import OpenGrammarCore

enum TextReplacer {
    enum Outcome {
        case replaced
        /// The text could not be put back, so it is on the clipboard.
        case copied
    }

    /// Whether an app is about to fetch the text it was given.
    ///
    /// It waits for us in the meantime. A question to it would wait for the app, so both would
    /// stand still until the question is given up.
    private(set) static var isPasting = false

    /// Returns when the app can be asked again.
    static func finishPasting() async {
        while isPasting { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// Puts `text` where `selection` was read from.
    static func replace(_ selection: Selection, with text: String) async -> Outcome {
        guard let pid = selection.pid, let app = NSRunningApplication(processIdentifier: pid),
            await activate(app)
        else { return copy(text) }
        if let element = selection.element, let range = selection.range {
            return await replace(range, expecting: selection.text, with: text, in: element)
        }
        guard await isKeyboardFree() else { return copy(text) }
        return await paste(text) ? .replaced : .copied
    }

    /// A part of a text field that has been told to be selected.
    struct Target {
        fileprivate var element: AXElement
        fileprivate var range: NSRange
        /// What was selected before.
        fileprivate(set) var before: NSRange?
        /// Whether the expected text is selected now. A busy page takes its time.
        fileprivate var isSelected: Task<Bool, Never>
    }

    /// Selects a part of a text field, or returns `nil` if key presses would not go there.
    static func select(
        _ range: NSRange, expecting expected: String, in element: AXElement
    ) -> Target? {
        guard NSApp.keyWindow == nil, element.hasKeyboard else { return nil }
        let before = element.selectedRange
        // The same word can be selected in another place.
        let isAmbiguous = isSame(element.selectedText, expected)
        if before != range { element.setRange(kAXSelectedTextRangeAttribute, range) }
        let isSelected = Task {
            let clock = ContinuousClock()
            let limit = clock.now + .milliseconds(800)
            while !Task.isCancelled {
                if isSame(element.selectedText, expected),
                    !isAmbiguous || element.selectedRange == range
                {
                    return true
                }
                if clock.now > limit { break }
                try? await Task.sleep(for: .milliseconds(4))
            }
            return false
        }
        return Target(element: element, range: range, before: before, isSelected: isSelected)
    }

    /// Selects again what was selected before. Nothing may stay selected that the next key
    /// press would overwrite.
    static func release(_ target: Target) {
        target.isSelected.cancel()
        guard let before = target.before, before != target.range else { return }
        target.element.setRange(kAXSelectedTextRangeAttribute, before)
    }

    /// Replaces a part of a text field, but only if the expected text is still there and the
    /// field has the keyboard.
    static func replace(
        _ range: NSRange, expecting expected: String, with text: String, in element: AXElement
    ) async -> Outcome {
        guard await isKeyboardFree(), let target = select(range, expecting: expected, in: element)
        else {
            Log.text.notice("The field lost the keyboard before its text could be replaced")
            return copy(text)
        }
        return await replace(target, with: text)
    }

    static func replace(_ target: Target, with text: String) async -> Outcome {
        let start = ContinuousClock.now
        guard await target.isSelected.value else {
            Log.text.notice("The text changed before it could be replaced")
            release(target)
            return copy(text)
        }
        let selected = start.duration(to: .now)
        // Pasting is what every app handles best: it can be undone and keeps the style.
        guard await paste(text) else {
            release(target)
            return .copied
        }
        Log.text.info(
            """
            Replaced: selected after \(selected / .milliseconds(1), format: .fixed(precision: 0)) ms, \
            taken after \(start.duration(to: .now) / .milliseconds(1), format: .fixed(precision: 0)) ms
            """)
        return .replaced
    }

    /// Fields differ in how they write the breaks between paragraphs.
    private static func isSame(_ selected: String?, _ expected: String) -> Bool {
        guard let selected, selected != expected else { return selected != nil }
        return expected.contains(where: \.isNewline)
            && selected.filter { !$0.isNewline } == expected.filter { !$0.isNewline }
    }

    private static func copy(_ text: String) -> Outcome {
        Clipboard.copy(text)
        return .copied
    }

    /// Whether no window of ours would receive the key press.
    private static func isKeyboardFree() async -> Bool {
        for _ in 0..<15 {
            if NSApp.keyWindow == nil { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private static func activate(_ app: NSRunningApplication) async -> Bool {
        if app.isTerminated { return false }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
            // Our panel had the keyboard. Give it a moment to go back to the app's window.
            try? await Task.sleep(for: .milliseconds(60))
            return true
        }
        app.activate()
        for _ in 0..<25 {
            try? await Task.sleep(for: .milliseconds(20))
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
                try? await Task.sleep(for: .milliseconds(60))
                return true
            }
        }
        return false
    }

    /// Returns as soon as the app has fetched the text. If it never does, the text stays on
    /// the clipboard for the user.
    private static func paste(_ text: String) async -> Bool {
        await finishPasting()
        let saved = Clipboard.snapshot()
        isPasting = true
        defer { isPasting = false }
        let passing = Clipboard.lend(text)
        Keyboard.pressCommand("v")
        for _ in 0..<300 where !passing.wasFetched {
            try? await Task.sleep(for: .milliseconds(5))
        }
        guard passing.wasFetched else {
            Log.text.notice("The app did not take the text")
            if NSPasteboard.general.changeCount == passing.changeCount { Clipboard.copy(text) }
            return false
        }
        if let saved {
            // A clipboard manager may have been first, so leave the app some time as well.
            Clipboard.restore(saved, after: .milliseconds(700), ifStill: passing.changeCount)
        }
        return true
    }
}
