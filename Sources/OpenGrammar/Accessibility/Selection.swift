import AppKit
import Carbon.HIToolbox
import OpenGrammarCore

/// A piece of text in another app, and how to find it again.
struct Selection {
    enum Origin {
        /// Selected by the user.
        case selection
        /// Nothing was selected, so this is what the user is writing.
        case field
        /// Typed or captured into our own panel.
        case manual
    }

    var text: String
    var origin: Origin
    /// The sentence around the text, to explain a word as it is used.
    var context: String?
    var isEditable: Bool
    /// False if the app does not say whether its text can be changed.
    var isEditableForSure = true
    var place: WritingPlace?
    var appName: String?
    var pid: pid_t?
    var element: AXElement?
    var range: NSRange?
    /// On screen, in AppKit coordinates.
    var rect: CGRect?
}

enum SelectionError: Error { case secureField }

enum SelectionReader {
    /// Longest field that is taken as a whole when nothing is selected.
    static let wholeFieldLimit = 6000

    /// Reads what the user has selected, or the text being written.
    static func read() async throws -> Selection? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let focused = focusedElement(in: app)
        if focused?.isSecure == true || IsSecureEventInputEnabled() && focused?.isSecure != false {
            throw SelectionError.secureField
        }
        if let selection = selection(in: app, focused: focused) { return selection }

        // The app says nothing is selected: use the text being written.
        if let focused, focused.isEditableText, let range = focused.selectedRange, range.length == 0,
            let value = focused.value
        {
            let cursor = UncountedBreaks(focused, text: value).textLocation(for: range.location)
            return field(focused, value: value, cursor: cursor, app: app)
        }
        // The app cannot tell: ask it to copy.
        return await copiedSelection(from: app, focused: focused)
    }

    static func focusedElement(in app: NSRunningApplication) -> AXElement? {
        let element = AXElement.application(app.processIdentifier)
        Electron.enableAccessibility(for: app, element: element)
        return element.element(kAXFocusedUIElementAttribute)
    }

    /// The selection as far as accessibility can tell, without touching the clipboard.
    static func selection(in app: NSRunningApplication, focused: AXElement?) -> Selection? {
        guard let focused, !focused.isSecure else { return nil }
        if let text = focused.selectedText, !text.isBlank {
            let range = focused.selectedRange
            var selection = make(text, .selection, app: app, element: focused)
            selection.range = range
            selection.rect = (range.flatMap { focused.bounds(for: $0) }
                ?? focused.markerSelection?.bounds).map(Screen.flip)
            if TextShape.isSingleTerm(text), var range, let value = focused.value {
                range.location = UncountedBreaks(focused, text: value)
                    .textLocation(for: range.location)
                selection.context = SentenceSplitter.sentences(in: value)
                    .first { NSIntersectionRange($0.range, range).length > 0 }?.text
            }
            return selection
        }
        if let marked = focused.markerSelection, !marked.text.isBlank {
            var selection = make(marked.text, .selection, app: app, element: focused)
            selection.rect = marked.bounds.map(Screen.flip)
            return selection
        }
        return nil
    }

    /// The whole field, or the paragraph with the cursor when the field is long.
    static func field(
        _ element: AXElement, value: String, cursor: Int, app: NSRunningApplication
    ) -> Selection? {
        let source = value as NSString
        var range = NSRange(location: 0, length: source.length)
        if source.length > wholeFieldLimit {
            range = source.paragraphRange(
                for: NSRange(location: min(cursor, source.length), length: 0))
        }
        let text = source.substring(with: range)
        guard !text.isBlank else { return nil }
        var selection = make(text, .field, app: app, element: element)
        selection.range = UncountedBreaks(element, text: value).fieldRange(for: range)
        let line = NSRange(location: max(0, min(cursor, source.length) - 1), length: 1)
        selection.rect =
            (RichText(element, text: value)?.bounds(for: line) ?? element.bounds(for: line)
            ?? element.visibleFrame).map(Screen.flip)
        return selection
    }

    private static func make(
        _ text: String, _ origin: Selection.Origin, app: NSRunningApplication, element: AXElement?
    ) -> Selection {
        Selection(
            text: text, origin: origin, isEditable: element?.isEditableText ?? true,
            place: place(of: app, element: element), appName: app.localizedName,
            pid: app.processIdentifier, element: element)
    }

    private static func copiedSelection(
        from app: NSRunningApplication, focused: AXElement?
    ) async -> Selection? {
        let board = NSPasteboard.general
        let saved = Clipboard.snapshot()
        let before = board.changeCount
        Keyboard.pressCommand("c")
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(20))
            if board.changeCount != before { break }
        }
        guard board.changeCount != before else {
            if let saved { undoLateCopy(since: before, saved) }
            return nil
        }
        // Some apps announce the copy before the text is there.
        try? await Task.sleep(for: .milliseconds(20))
        let text = board.string(forType: .string)
        if let saved { Clipboard.restore(saved) }
        guard let text, !text.isBlank else { return nil }
        var selection = make(text, .selection, app: app, element: focused)
        if focused?.describesText != true {
            // The app knows nothing about its text. If it cannot be replaced after all, the
            // result ends up on the clipboard.
            selection.isEditable = true
            selection.isEditableForSure = false
        }
        return selection
    }

    /// A slow app may still answer the ⌘C that nobody waits for any more.
    private static func undoLateCopy(since before: Int, _ saved: Clipboard.Snapshot) {
        Task {
            let board = NSPasteboard.general
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                if board.changeCount == before { continue }
                if !Clipboard.isOurs { Clipboard.restore(saved) }
                return
            }
        }
    }

    // MARK: - Place

    static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome",
        "com.google.Chrome.canary", "company.thebrowser.Browser", "company.thebrowser.dia",
        "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox", "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera", "org.chromium.Chromium",
    ]

    static func place(of app: NSRunningApplication, element: AXElement?) -> WritingPlace? {
        guard let bundleID = app.bundleIdentifier else { return nil }
        guard browsers.contains(bundleID) else { return WritingPlace(bundleID: bundleID) }
        return WritingPlace(bundleID: bundleID, host: element.flatMap(host))
    }

    private static func host(of element: AXElement) -> String? {
        // The outermost page decides: editors are often in a frame from another address.
        var host: String?
        var current: AXElement? = element
        for _ in 0..<60 {
            guard let node = current, let role = node.role else { break }
            if role == "AXWebArea" {
                let url = node.raw(kAXURLAttribute) as? URL
                if let found = url?.host() { host = found }
            }
            if role == kAXWindowRole { break }
            current = node.parent
        }
        return host
    }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

/// Electron and Chromium apps describe their content only when asked to.
enum Electron {
    private static var enabled: Set<pid_t> = []

    static func enableAccessibility(for app: NSRunningApplication, element: AXElement) {
        guard !enabled.contains(app.processIdentifier) else { return }
        // An app that is still starting does not answer. Ask it again next time.
        guard element.set("AXManualAccessibility", kCFBooleanTrue) != .cannotComplete else { return }
        enabled.insert(app.processIdentifier)
        if let bundleID = app.bundleIdentifier, SelectionReader.browsers.contains(bundleID),
            bundleID != "com.apple.Safari", bundleID != "org.mozilla.firefox"
        {
            element.set("AXEnhancedUserInterface", kCFBooleanTrue)
        }
    }
}
