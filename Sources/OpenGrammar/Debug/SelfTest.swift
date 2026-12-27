#if DEBUG
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenGrammarCore

/// Runs reading, underlining and screen text against a text field of this app itself, which
/// works without the accessibility permission.
enum SelfTest {
    private static var failures = 0
    private static var live: LiveController?

    static func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
        if !passed { failures += 1 }
        print(passed ? "PASS" : "FAIL", name, passed ? "" : detail())
    }

    /// A click on a marked word in the panel takes the correction back, a second one returns it.
    private static func takingBack(_ panel: PanelController) async {
        var selection = Selection(
            text: "yarin toplantiya bende geliyorum", origin: .selection, context: nil,
            isEditable: true, place: nil)
        selection.rect = CGRect(x: Preview.area.minX + 90, y: Preview.area.maxY - 60, width: 200, height: 20)
        panel.show(selection, action: .correct)
        while panel.model.phase == .working { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(500))
        defer { panel.close() }
        guard let window = NSApp.windows.first(where: { $0 is FloatingPanel && $0.canBecomeKey && $0.isVisible })
        else { return check("the panel opens", false) }
        // As in real use: the panel has the keyboard, and the cursor is in the question field.
        window.makeKey()
        try? await Task.sleep(for: .milliseconds(200))
        // The first word: below the title of the answer, at its left edge.
        let point = CGPoint(
            x: Style.shadowMargin + 44, y: window.frame.height - Style.shadowMargin - 70)
        for expected in [1, 0] {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                {
                    window.sendEvent(event)
                }
                // SwiftUI needs to see the press before the release.
                try? await Task.sleep(for: .milliseconds(120))
            }
            let declined = panel.model.declined
            check(
                expected == 1 ? "click takes a correction back" : "second click returns it",
                declined.count == expected && panel.model.result.hasPrefix(expected == 1 ? "yarin" : "Yarın"),
                "\(declined.map(\.original)), \(panel.model.result)")
        }
    }

    /// One field for questions and for texts, when nothing was selected.
    private static func typing(_ panel: PanelController) async {
        let model = panel.model
        // Opened again while it still fades.
        var lost: [Int] = []
        for pause in [10, 20, 40, 50, 60, 70, 80, 90, 95, 100, 105, 110, 130] {
            panel.show(nil)
            try? await Task.sleep(for: .milliseconds(200))
            panel.close()
            try? await Task.sleep(for: .milliseconds(pause))
            panel.show(nil)
            model.input = "x"
            try? await Task.sleep(for: .milliseconds(250))
            if !panel.isOpen || model.input != "x" { lost.append(pause) }
            panel.close()
            try? await Task.sleep(for: .milliseconds(150))
        }
        check("stays when opened again right after closing", lost.isEmpty, "gone after \(lost) ms")
        func finish() async {
            while model.phase == .working { try? await Task.sleep(for: .milliseconds(30)) }
        }
        panel.show(nil)
        defer { panel.close() }
        check("nothing to work on at first", !model.hasText && !model.hasAnswer)
        model.input = "şu cümlenin ingilizcesi nedir: yarın toplantıya katılamayacağım"
        check("typing makes the choices available", model.hasText)
        model.confirm()
        await finish()
        check(
            "answers a question without a text",
            model.output.lowercased().contains("meeting") && model.output.contains("tomorrow"), model.output)
        check("shows the question and empties the field", model.asked?.hasPrefix("şu cümlenin") == true && model.input.isEmpty)
        model.run(.rewrite(.formal))
        await finish()
        check("goes on with the answer", model.output.lowercased().contains("meeting"), model.output)
        model.input = "yarin gorusuruz"
        model.run(.correct)
        await finish()
        check("corrects what was typed", model.result.hasPrefix("Yarın görüşürüz"), model.result)
        model.input = "ingilizceye çevir"
        model.confirm()
        await finish()
        check("a wish is about the text on screen", model.output.lowercased().contains("tomorrow"), model.output)

        func language() -> Language? { TextShape.language(of: model.output, expected: [.turkish, .english]) }
        model.input = "yarin geliyormusun bana haber ver"
        model.translate(to: .english)
        await finish()
        let plain = model.output
        check("translates", language() == .english, plain)
        model.choose(.formal)
        await finish()
        let formal = model.output
        check("a tone stays in the language of the translation", language() == .english && formal != plain, formal)
        model.nextTone()
        await finish()
        check("so does the next tone", language() == .english && model.action?.tone == .neutral, model.output)
        model.choose(.neutral)
        await finish()
        check("a second click takes the tone back", model.output == plain, model.output)
        model.run(.rewrite(.formal))
        await finish()
        check("the first text is still there", language() == .turkish, model.output)
        model.translate(to: .english)
        await finish()
        check("the order makes no difference", model.output == formal, model.output)
        model.input = "naber kanka"
        model.choose(.formal)
        await finish()
        check("a new text starts without a translation", model.action == .rewrite(.formal), model.output)
    }

    /// Which taps open the panel. The events go straight to the monitor, not to the system.
    private static func taps() {
        func opens(_ modifier: Trigger.Modifier, _ keys: [Int], typing: Bool = false) -> Int {
            let monitor = TriggerMonitor()
            var count = 0, time = 100.0
            monitor.onTrigger = { count += 1 }
            func send(_ type: NSEvent.EventType, _ key: Int, _ flags: NSEvent.ModifierFlags) {
                time += 0.06
                let isKey = type == .keyDown
                if let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: flags, timestamp: time, windowNumber: 0,
                    context: nil, characters: isKey ? "A" : "", charactersIgnoringModifiers: isKey ? "a" : "",
                    isARepeat: false, keyCode: UInt16(key))
                {
                    monitor.handle(event, modifier)
                }
            }
            for key in keys {
                send(.flagsChanged, key, key == kVK_Control ? .control : .shift)
                if typing { send(.keyDown, kVK_ANSI_A, .shift) }
                send(.flagsChanged, key, [])
            }
            return count
        }
        let left = kVK_Shift, right = kVK_RightShift
        check("left shift twice opens", opens(.shift, [left, left]) == 1)
        check("left shift once does not", opens(.shift, [left]) == 0)
        check("right shift twice does not", opens(.shift, [right, right]) == 0)
        check("one shift after the other does not", opens(.shift, [left, right]) == 0 && opens(.shift, [right, left]) == 0)
        check("left shift twice still opens after the right one", opens(.shift, [right, left, left]) == 1)
        check("capital letters do not", opens(.shift, [left, left, left], typing: true) == 0)
        check("control twice opens when chosen", opens(.control, [kVK_Control, kVK_Control]) == 1)
    }

    static func run(_ panel: PanelController) async {
        setlinebuf(stdout)
        taps()
        await typing(panel)
        let area = Preview.area
        let window = NSWindow(
            contentRect: area.insetBy(dx: 120, dy: 170), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.title = "SelfTest"
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.font = .systemFont(ofSize: 17)
        view.isContinuousSpellCheckingEnabled = false
        view.textContainerInset = NSSize(width: 10, height: 12)
        view.string = """
            Yarin toplantıya bende geliyorum. Bu cümlede hiçbir hata yok.
            Herkez orda olucak, sunumuda hazırladım 🎉 sonra görüşürüz.
            I has a question about the invoice. Teşekkürler!
            """ + String(repeating: "\n", count: 14) + "Birşey soracağım."
        window.contentView = scroll
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(400))

        guard let element = textArea(in: .application(ProcessInfo.processInfo.processIdentifier), depth: 6)
        else {
            check("find the text view", false, "no text area")
            return
        }
        check("editable", element.isEditableText)
        check("value", element.value == view.string)

        let text = view.string as NSString
        for word in ["bende", "olucak", "sonra görüşürüz", "question"] {
            let range = text.range(of: word)
            let expected = view.firstRect(forCharacterRange: range, actualRange: nil)
            let found = element.bounds(for: range).map(Screen.flip) ?? .zero
            check(
                "bounds of \(word)",
                abs(found.minX - expected.minX) < 2 && abs(found.minY - expected.minY) < 3
                    && abs(found.width - expected.width) < 3, "\(found) ≠ \(expected)")
        }

        let range = text.range(of: "bende geliyorum")
        element.setRange(kAXSelectedTextRangeAttribute, range)
        try? await Task.sleep(for: .milliseconds(80))
        let selection = SelectionReader.selection(in: .current, focused: element)
        check("selected text", selection?.text == "bende geliyorum", "\(selection?.text ?? "nil")")
        check("selected range", selection?.range == range)
        element.setRange(kAXSelectedTextRangeAttribute, NSRange(location: text.length, length: 0))

        view.scrollRangeToVisible(NSRange(location: 0, length: 0))
        await holding(view, element)
        await underlines(view, element)
        await typing(view, element)
        await clipboard()
        await screenText()
        await takingBack(panel)
        await markOnScreen(window, view)
        print(failures == 0 ? "SELFTEST OK" : "SELFTEST \(failures) FAILED")
    }

    /// What opens the card of a word. The events go straight to the controller.
    private static func holding(_ view: NSTextView, _ element: AXElement) async {
        let lookup = LookupController()
        lookup.app = { _ in .current }
        var place = CGPoint.zero
        lookup.pointer = { place }
        let text = view.string as NSString
        func middle(of word: String) -> CGPoint {
            let rect = view.firstRect(forCharacterRange: text.range(of: word), actualRange: nil)
            return CGPoint(x: rect.midX, y: rect.midY)
        }
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            let event = type == .keyDown
                ? NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)
                : NSEvent.mouseEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            place = point
            if let event { lookup.handle(event, at: point) }
        }
        let clock = ContinuousClock()
        var delays: [Int] = []
        func hold(_ point: CGPoint) async -> String? {
            let start = clock.now
            send(.leftMouseDown, point)
            // The card of the word before fades first.
            try? await Task.sleep(for: .milliseconds(300))
            while !lookup.isOpen, clock.now - start < .milliseconds(1500) {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard lookup.isOpen else { return nil }
            delays.append(Int((clock.now - start) / .milliseconds(1)))
            return lookup.model.selection?.text
        }

        for word in ["toplantıya", "hiçbir", "Herkez", "görüşürüz", "invoice"] {
            let found = await hold(middle(of: word))
            check("holding on \(word) opens it", found == word, found ?? "nil")
        }
        print("     open after holding for, in ms:", delays)
        // The first ones wait while the model is loaded.
        check("opens in time", delays.sorted().prefix(3).allSatisfy { $0 < 500 })
        check(
            "knows the sentence", lookup.model.selection?.context == "I has a question about the invoice.",
            lookup.model.selection?.context ?? "nil")
        let invoice = middle(of: "invoice")
        let rect = lookup.model.selection?.rect ?? .zero
        check("knows where the word is", rect.contains(invoice) && rect.width < 80, "\(rect)")
        check("marks the word", lookup.highlight.area == rect, "\(lookup.highlight.area ?? .zero)")
        send(.leftMouseUp, invoice)
        try? await Task.sleep(for: .milliseconds(150))
        check("stays open when released", lookup.isOpen)
        while lookup.model.phase == .working { try? await Task.sleep(for: .milliseconds(30)) }
        let lines = lookup.model.output.split(separator: "\n").count
        check("explains it in three lines", lines == 3, lookup.model.output)
        send(.keyDown, invoice)
        try? await Task.sleep(for: .milliseconds(200))
        check("a key closes it", !lookup.isOpen && lookup.highlight.area == nil)

        send(.leftMouseDown, invoice)
        try? await Task.sleep(for: .milliseconds(200))
        send(.leftMouseUp, invoice)
        try? await Task.sleep(for: .milliseconds(500))
        check("a click does not open it", !lookup.isOpen)
        send(.leftMouseDown, invoice)
        try? await Task.sleep(for: .milliseconds(100))
        send(.leftMouseDragged, CGPoint(x: invoice.x + 9, y: invoice.y))
        try? await Task.sleep(for: .milliseconds(600))
        check("dragging does not open it", !lookup.isOpen)
        let frame = view.window!.frame
        let isEmpty = await hold(CGPoint(x: frame.maxX - 30, y: middle(of: "bende").y)) == nil
        check("holding beside the text does not open it", isEmpty)

        // Web pages cannot say which character is at a point, only where a part of the text is.
        let words = WordSplitter.words(in: view.string)[...]
        for word in ["Yarin", "geliyorum", "sunumuda", "question"] {
            let point = Screen.flip(CGRect(origin: middle(of: word), size: .zero)).origin
            let found = WordFinder.word(at: point, in: words) { element.bounds(for: $0) }?.text
            check("finds \(word) by its frame alone", found == word, found ?? "nil")
        }

        element.setRange(kAXSelectedTextRangeAttribute, text.range(of: "sonra görüşürüz"))
        try? await Task.sleep(for: .milliseconds(80))
        let selected = await hold(middle(of: "sonra"))
        check("holding on selected text takes all of it", selected == "sonra görüşürüz", selected ?? "nil")
        check("selected text is not marked twice", lookup.highlight.area == nil)
        element.setRange(kAXSelectedTextRangeAttribute, NSRange(location: text.length, length: 0))
        try? await Task.sleep(for: .milliseconds(80))

        send(.leftMouseDown, invoice)
        try? await Task.sleep(for: .milliseconds(80))
        send(.leftMouseDragged, CGPoint(x: invoice.x + 9, y: invoice.y + 4))
        element.setRange(
            kAXSelectedTextRangeAttribute, NSRange(location: text.range(of: "invoice").location + 3, length: 2))
        let start = clock.now
        lookup.pressFirmly()
        while !lookup.isOpen, clock.now - start < .seconds(1) { try? await Task.sleep(for: .milliseconds(5)) }
        let wait = Int((clock.now - start) / .milliseconds(1))
        check("a firm press opens it at once", lookup.isOpen && wait < 100, "\(wait) ms")
        let whole = lookup.model.selection?.text
        check("a finger that slips still gets the whole word", whole == "invoice", whole ?? "nil")
        send(.leftMouseDragged, CGPoint(x: invoice.x + 12, y: invoice.y))
        send(.leftMouseUp, invoice)
        if let still = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)
            .flatMap(NSEvent.init(cgEvent:))
        { lookup.handle(still, at: invoice) }
        lookup.appChanged(to: .current)
        try? await Task.sleep(for: .milliseconds(300))
        check("stays open while the finger lifts", lookup.isOpen)
        send(.leftMouseDown, invoice)
        send(.leftMouseUp, invoice)
        try? await Task.sleep(for: .milliseconds(600))
        check("the next click closes it", !lookup.isOpen)
        lookup.isBusy = { true }
        let whileBusy = await hold(invoice)
        check("nothing opens over an open panel", whileBusy == nil)
        lookup.close()
        element.setRange(kAXSelectedTextRangeAttribute, NSRange(location: text.length, length: 0))
        view.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    /// Types without stopping and measures how long the lines take.
    private static func typing(_ view: NSTextView, _ element: AXElement) async {
        let before = view.string
        view.string = ""
        let live = LiveController()
        self.live = live
        live.watch(element, in: WritingPlace(bundleID: "com.apple.mail"))
        let clock = ContinuousClock()
        var ended: [String: ContinuousClock.Instant] = [:]
        var marked: [String: ContinuousClock.Instant] = [:]
        func look() {
            live.refresh()
            for mark in live.marks where marked[mark.change.original] == nil {
                marked[mark.change.original] = clock.now
            }
        }
        for character in "Herkez orda olucak. Birşey soracağım ama yanlız kısa. Sunumuda hazırladım" {
            view.string.append(character)
            view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
            for word in ["olucak.", "kısa.", "hazırladım"] where view.string.hasSuffix(word) {
                ended[word] = clock.now
            }
            for _ in 0..<7 {
                try? await Task.sleep(for: .milliseconds(10))
                look()
            }
        }
        for _ in 0..<300 where marked["Sunumuda"] == nil {
            try? await Task.sleep(for: .milliseconds(10))
            look()
        }
        func delay(_ word: String, after end: String) -> Int {
            guard let mark = marked[word], let end = ended[end] else { return -1 }
            return Int(end.duration(to: mark) / .milliseconds(1))
        }
        let delays = [
            delay("Herkez", after: "olucak."), delay("yanlız", after: "kısa."),
            delay("Sunumuda", after: "hazırladım"),
        ]
        print("     lines after the end of the sentence, in ms:", delays)
        check("marks a finished sentence while typing goes on", (0..<1500).contains(delays[0]))
        live.stopWatching()
        view.string = before
    }

    private static func underlines(_ view: NSTextView, _ element: AXElement) async {
        let live = LiveController()
        self.live = live
        let clock = ContinuousClock()
        let start = clock.now
        live.watch(element, in: WritingPlace(bundleID: "com.apple.mail"))
        func wait(_ seconds: Int, until done: () -> Bool) async {
            let limit = clock.now + .seconds(seconds)
            while !done(), clock.now < limit { try? await Task.sleep(for: .milliseconds(50)) }
        }
        func found() -> [String] { live.issues.map { "\($0.original)→\($0.replacement)" } }
        await wait(25) { found().contains { $0.hasPrefix("Yarin") } && found().contains { $0.hasPrefix("has") } }
        print("     underlined after \(clock.now - start):", found())
        for expected in ["Yarin→Yarın", "bende→ben de", "Herkez→Herkes", "Birşey→Bir şey"] {
            check("finds \(expected)", found().contains(expected))
        }
        check("leaves correct sentences", !found().contains { $0.contains("hiçbir") || $0.contains("Teşekkür") })
        try? await Task.sleep(for: .milliseconds(300))
        for mark in live.marks {
            let expected = view.firstRect(forCharacterRange: mark.change.range, actualRange: nil)
            check("mark under \(mark.change.original)", abs(mark.rect.minX - expected.minX) < 2)
        }
        check(
            "nothing is marked outside the visible part",
            !live.marks.contains { $0.change.original == "Birşey" })
        await Preview.capture("self-underlines")

        // Scrolled without a wheel: the lines have to follow, vanish and come back.
        func isUnderWord() -> Bool {
            !live.marks.isEmpty && live.marks.allSatisfy { mark in
                let expected = view.firstRect(forCharacterRange: mark.change.range, actualRange: nil)
                return abs(mark.rect.minX - expected.minX) < 2 && abs(mark.rect.minY - expected.minY) < 3
            }
        }
        func scroll(to y: CGFloat) async {
            view.scroll(NSPoint(x: 0, y: y))
            try? await Task.sleep(for: .milliseconds(100))
            live.refresh()
            try? await Task.sleep(for: .milliseconds(200))
        }
        await scroll(to: 25)
        check("lines follow scrolling", isUnderWord() && live.marks.count < live.issues.count - 1)
        await scroll(to: 1000)
        check("lines of hidden words go", live.marks.map(\.change.original) == ["Birşey"])
        await scroll(to: 0)
        check("lines come back", isUnderWord() && live.marks.contains { $0.change.original == "Yarin" })

        // An edit before a mistake moves its underline and keeps it.
        view.insertText("Merhaba! ", replacementRange: NSRange(location: 0, length: 0))
        NSAccessibility.post(element: view, notification: .valueChanged)
        live.refresh()
        let moved = live.issues.first { $0.original == "Herkez" }
        check(
            "follows an edit",
            moved?.range == (view.string as NSString).range(of: "Herkez"), "\(found())")
        // Correcting it by hand removes it.
        view.insertText("Herkes", replacementRange: (view.string as NSString).range(of: "Herkez"))
        live.refresh()
        check("goes when corrected", !found().contains("Herkez→Herkes"))

        view.string = "Her şey yolunda."
        live.refresh()
        await wait(3) { live.issues.isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        check("no underline in correct text", live.issues.isEmpty && live.marks.isEmpty)
        live.stop()
    }

    /// The user's clipboard has to survive two loans in a row.
    private static func clipboard() async {
        let board = NSPasteboard.general
        guard let users = Clipboard.snapshot() else {
            print("     clipboard cannot be read, access: \(board.accessBehavior.rawValue)")
            return
        }
        board.clearContents()
        board.setString("what the user had", forType: .string)
        for text in ["first", "second"] {
            let saved = Clipboard.snapshot()
            let passing = Clipboard.lend(text)
            check("\(text) is not fetched yet", !passing.wasFetched)
            check("\(text) arrives", board.string(forType: .string) == text && passing.wasFetched)
            if let saved {
                Clipboard.restore(saved, after: .milliseconds(200), ifStill: passing.changeCount)
            }
        }
        try? await Task.sleep(for: .milliseconds(350))
        check(
            "the user's clipboard is back", board.string(forType: .string) == "what the user had")
        Clipboard.restore(users)
    }

    private static func screenText() async {
        let text = "Bugünkü toplantıyı öğleden sonraya\nerteledik. Şu an ığdır çok güzel."
        let size = NSSize(width: 640, height: 120)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            (text as NSString).draw(
                in: rect.insetBy(dx: 20, dy: 20),
                withAttributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        let picture = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        let read = (try? await ScreenTextCapture.recognize(picture)) ?? nil
        check(
            "reads text from a picture",
            read == text.replacingOccurrences(of: "\n", with: " "), read ?? "nil")
    }

    /// Drags a frame over the test window, the way the user would.
    private static func markOnScreen(_ window: NSWindow, _ view: NSTextView) async {
        let sentence = "Kargonuz yarın öğleden sonra teslim edilecek."
        view.string = sentence
        try? await Task.sleep(for: .milliseconds(300))
        let capture = ScreenTextCapture()
        var result: (text: String?, rect: CGRect)?
        capture.start { result = ($0, $1) }
        let line = view.firstRect(
            forCharacterRange: NSRange(location: 0, length: view.string.utf16.count),
            actualRange: nil
        ).insetBy(dx: -8, dy: -8)
        guard let shade = capture.windows.first(where: { $0.frame.intersects(line) }) else {
            check("covers the screen", false)
            return
        }
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            let event = NSEvent.mouseEvent(
                with: type, location: shade.convertPoint(fromScreen: point), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: shade.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            if let event { shade.sendEvent(event) }
        }
        send(.leftMouseDown, CGPoint(x: line.minX, y: line.maxY))
        send(.leftMouseDragged, CGPoint(x: line.maxX, y: line.minY))
        await Preview.capture("self-mark")
        send(.leftMouseUp, CGPoint(x: line.maxX, y: line.minY))
        for _ in 0..<60 where result == nil { try? await Task.sleep(for: .milliseconds(50)) }
        // What was read is not printed: another window could have been in front.
        check("reads the marked part of the screen", result?.text == sentence, "read something else")
        check("knows where it was", result.map { abs($0.rect.minX - line.minX) < 2 } ?? false)
        check("closes the shade", !capture.isActive)
    }

    private static func textArea(in element: AXElement, depth: Int) -> AXElement? {
        if element.role == kAXTextAreaRole { return element }
        guard depth > 0, let children = element.raw(kAXChildrenAttribute) as? [AXUIElement] else {
            return nil
        }
        return children.lazy.compactMap { textArea(in: AXElement($0), depth: depth - 1) }.first
    }
}
#endif
