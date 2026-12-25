#if DEBUG
import AppKit
import ApplicationServices
import OpenGrammarCore

/// Says what the apps that are open tell about the text field they have the cursor in.
///
/// Changes nothing, takes no keyboard and prints no text, only counts and frames.
enum FieldTest {
    /// With `OG_PID`, underlines the test text in the fields of that app, in front or not.
    private static func underline(_ pid: pid_t) async {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        while ModelManager.shared.state == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        let element = AXElement.application(pid)
        Electron.enableAccessibility(for: app, element: element)
        try? await Task.sleep(for: .seconds(1))
        guard let window = element.element(kAXMainWindowAttribute)
            ?? (element.raw(kAXWindowsAttribute) as? [AXUIElement])?.first.map(AXElement.init)
        else {
            print("no window")
            return
        }
        var seen = 0
        for field in textFields(in: window, depth: 0, seen: &seen)
        where field.value?.contains("bende") == true {
            describe(field)
            let text = field.value ?? ""
            for word in ["Yarin", "bende", "Herkez", "olucak", "has"] {
                let range = (text as NSString).range(of: word)
                guard range.length > 0 else { continue }
                print("   \(word) at \(range.location):", field.bounds(for: range).map { "\($0)" } ?? "nil",
                    "text there:", field.string(for: range) ?? "nil")
            }
            if ProcessInfo.processInfo.environment["OG_TREE"] != nil {
                tree(field, 1)
                continue
            }
            let live = LiveController()
            let start = ContinuousClock.now
            live.watch(field, in: SelectionReader.place(of: app, element: field))
            for _ in 0..<300 where live.marks.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
            print("   first mark after \(Int(start.duration(to: .now) / .milliseconds(1))) ms")
            for _ in 0..<150 where !["bende", "Yarin"].allSatisfy({ word in live.marks.contains { $0.change.original == word } })
                || text.contains("Herkez") && !live.marks.contains { $0.change.original == "Herkez" }
            {
                try? await Task.sleep(for: .milliseconds(20))
            }
            print("   all after \(Int(start.duration(to: .now) / .milliseconds(1))) ms")
            let breaks = UncountedBreaks(field, text: text)
            for issue in live.issues {
                let found = field.string(for: breaks.fieldRange(for: issue.range))
                print("   \(found == issue.original ? "PASS" : "FAIL") range of \(issue.original)", found ?? "nil")
            }
            print("   issues:", live.issues.map { "\($0.original)→\($0.replacement)" })
            print("   marks:", live.marks.map { "\($0.change.original) \(Int($0.rect.minX)),\(Int($0.rect.width))" })
            live.dismissCard()
            live.stopWatching()
        }
    }

    /// Applies corrections in a field of a background browser, whose test script pastes.
    private static func applying(_ pid: pid_t) async {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        while ModelManager.shared.state == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        let element = AXElement.application(pid)
        Electron.enableAccessibility(for: app, element: element)
        var field: AXElement?
        for _ in 0..<40 where field == nil {
            try? await Task.sleep(for: .milliseconds(200))
            guard let frame = (element.raw(kAXWindowsAttribute) as? [AXUIElement])?.first.map(AXElement.init)?.frame
            else { continue }
            var hit = element.element(at: CGPoint(x: frame.minX + 110, y: frame.minY + 125))
            for _ in 0..<5 where hit?.role != kAXTextAreaRole { hit = hit?.parent }
            if hit?.role == kAXTextAreaRole { field = hit }
        }
        guard let field else { return print("no field") }
        Keyboard.stand = { _ in
            URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:9378/paste")!).resume()
        }
        field.set(kAXFocusedAttribute, kCFBooleanTrue)
        try? await Task.sleep(for: .milliseconds(500))
        print("   has the keyboard:", field.hasKeyboard)
        let live = LiveController()
        live.watch(field, in: SelectionReader.place(of: app, element: field))
        let clock = ContinuousClock()
        for word in ["Yarin", "bende", "Herkez", "orda"] {
            let limit = clock.now + .seconds(8)
            while !live.marks.contains(where: { $0.change.original == word }), clock.now < limit {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard let change = live.issues.first(where: { $0.original == word }) else {
                print("   no", word)
                continue
            }
            guard let shown = live.marks.first(where: { $0.change == change }) else { continue }
            live.showCard(of: shown)
            try? await Task.sleep(for: .milliseconds(400))
            if word == "Yarin" {
                // Changing one's mind leaves everything as it was.
                let before = field.selectedRange
                await live.shownCard.click(holding: .milliseconds(150), slipping: true)
                try? await Task.sleep(for: .milliseconds(400))
                print("   slipped off:", field.selectedRange == before && field.value?.contains(word) == true ? "PASS" : "FAIL")
            }
            // As in real use, where timers and key presses make the app look at the field.
            let asking = Task {
                while !Task.isCancelled {
                    live.refresh()
                    try? await Task.sleep(for: .milliseconds(3))
                }
            }
            defer { asking.cancel() }
            await live.shownCard.click(holding: .milliseconds(90))
            let start = clock.now
            var mark: Duration?, text: Duration?
            while clock.now - start < .seconds(3), mark == nil || text == nil {
                if mark == nil, !live.marks.contains(where: { $0.change == change }) { mark = clock.now - start }
                if text == nil, field.value?.contains(word) == false { text = clock.now - start }
                try? await Task.sleep(for: .milliseconds(2))
            }
            func ms(_ time: Duration?) -> String { time.map { "\(Int($0 / .milliseconds(1))) ms" } ?? "never" }
            print("  ", word, "line gone after", ms(mark), "text changed after", ms(text))
            try? await Task.sleep(for: .milliseconds(900))
        }
        print("  ", field.value ?? "nil")
        live.stopWatching()
    }

    /// How long a field needs to report a selection it was given, by different attributes.
    private static func selecting(_ pid: pid_t) async {
        let app = AXElement.application(pid)
        guard let running = NSRunningApplication(processIdentifier: pid) else { return }
        Electron.enableAccessibility(for: running, element: app)
        var fields: [AXElement] = []
        let clock = ContinuousClock()
        for turn in 0..<2 {
            guard let frame = (app.raw(kAXWindowsAttribute) as? [AXUIElement])?.first.map(AXElement.init)?.frame
            else { return print("no window") }
            for y in stride(from: frame.minY + 100, to: frame.maxY, by: 10) {
                var hit = app.element(at: CGPoint(x: frame.minX + 110, y: y))
                for _ in 0..<5 where hit?.role != kAXTextAreaRole { hit = hit?.parent }
                if turn == 1, let hit, hit.role == kAXTextAreaRole, !fields.contains(hit) { fields.append(hit) }
                if turn == 1 { try? await Task.sleep(for: .milliseconds(30)) }
            }
            try? await Task.sleep(for: .seconds(2))
        }
        for field in fields {
            guard let text = field.value, text.utf16.count > 20, !text.contains("://") else { continue }
            field.set(kAXFocusedAttribute, kCFBooleanTrue)
            try? await Task.sleep(for: .milliseconds(400))
            let words = WordSplitter.words(in: text)
            var times: [String] = []
            for word in [words[1], words[3], words[0], words[2], words[1]] {
                let start = clock.now
                field.setRange(kAXSelectedTextRangeAttribute, word.range)
                let set = clock.now - start
                var range: Duration?, string: Duration?
                while clock.now - start < .seconds(1), range == nil || string == nil {
                    if range == nil, field.selectedRange == word.range { range = clock.now - start }
                    if string == nil, field.selectedText == word.text { string = clock.now - start }
                    try? await Task.sleep(for: .milliseconds(2))
                }
                func ms(_ time: Duration?) -> String { time.map { "\(Int($0 / .milliseconds(1)))" } ?? "never" }
                times.append("\(ms(set))/\(ms(range))/\(ms(string))")
                try? await Task.sleep(for: .milliseconds(300))
            }
            print("  ", field.role ?? "?", "call/range/text ms:", times.joined(separator: "  "))
        }
    }

    private static var kinds: [String: Int] = [:]

    /// Counts for a minute which kinds of mouse and trackpad events reach an event tap.
    private static func presses() async {
        let types: [UInt64] = [1, 2, 6, 29, 30, 31, 32, 33, 34]
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1 },
            callback: { _, type, event, _ in
                MainActor.assumeIsolated {
                    var name = "type \(type.rawValue)"
                    if type.rawValue >= 29, let event = NSEvent(cgEvent: event) {
                        name += " as \(event.type.rawValue)"
                        if event.type == .pressure { name += " stage \(event.stage)" }
                    }
                    FieldTest.kinds[name, default: 0] += 1
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: nil)
        guard let tap else { return print("no tap") }
        CFRunLoopAddSource(
            CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        try? await Task.sleep(for: .seconds(60))
        for (name, count) in kinds.sorted(by: { $0.key < $1.key }) { print("  ", name, count) }
    }

    /// Holds the button at `OG_AT` (from the top left of the screen), without touching the mouse.
    private static func card(_ pid: pid_t) async {
        let numbers = (ProcessInfo.processInfo.environment["OG_AT"] ?? "").split(separator: ",").compactMap { Double($0) }
        guard let app = NSRunningApplication(processIdentifier: pid), numbers.count == 2 else { return }
        let place = Screen.flip(CGRect(x: numbers[0], y: numbers[1], width: 0, height: 0)).origin
        let lookup = LookupController()
        lookup.pointer = { place }
        print("   under the mouse:", WordFinder.app(at: place)?.processIdentifier == app.processIdentifier)
        for turn in ["first", "second"] {
            guard let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            let clock = ContinuousClock()
            let start = clock.now
            lookup.handle(event, at: place)
            try? await Task.sleep(for: .milliseconds(300))
            while !lookup.isOpen, clock.now - start < .seconds(3) { try? await Task.sleep(for: .milliseconds(10)) }
            print("  ", turn, lookup.isOpen ? "opens after \(clock.now - start)" : "does not open")
            guard lookup.isOpen else { continue }
            print("  ", lookup.model.selection?.text ?? "nil", "|", lookup.model.selection?.context ?? "nil")
            while lookup.model.phase == .working { try? await Task.sleep(for: .milliseconds(50)) }
            print(lookup.model.output)
            lookup.close()
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    /// With `OG_WORDS`, prints the words found by going over the window of that app in lines.
    private static func words(_ pid: pid_t) async {
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "presses" { return await presses() }
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "applying" { return await applying(pid) }
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "selecting" { return await selecting(pid) }
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "trackpad" {
            // Only the title of the page that the button opens.
            AppleLookUp.shared.openSettings()
            try? await Task.sleep(for: .seconds(4))
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first
            let window = app.flatMap {
                (AXElement.application($0.processIdentifier).raw(kAXWindowsAttribute) as? [AXUIElement])?.first
            }
            print("   opened:", window.map(AXElement.init)?.string(kAXTitleAttribute) ?? "nothing")
            return
        }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        let element = AXElement.application(pid)
        Electron.enableAccessibility(for: app, element: element)
        try? await Task.sleep(for: .seconds(1.5))
        guard let window = (element.raw(kAXWindowsAttribute) as? [AXUIElement])?.first.map(AXElement.init),
            let frame = window.frame.map(Screen.flip)
        else {
            print("no window")
            return
        }
        for x in stride(from: frame.minX + 30, to: frame.maxX, by: 60) {
            for y in stride(from: frame.minY + 30, to: frame.maxY, by: 60) {
                WordFinder.prepare(at: CGPoint(x: x, y: y), in: app)
            }
        }
        try? await Task.sleep(for: .seconds(1))
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "hold" {
            // The same word over and over, while the app is told that the button goes down.
            var place: CGPoint?
            for y in stride(from: frame.maxY - 14, to: frame.minY, by: -8) where place == nil {
                for x in stride(from: frame.minX + 4, to: frame.maxX, by: 10) where place == nil {
                    let point = CGPoint(x: x, y: y)
                    if WordFinder.find(at: point, in: app)?.text == "güzel" { place = point }
                }
            }
            guard let place else { return print("no word to hold") }
            let clock = ContinuousClock()
            for _ in 0..<36 {
                var found: Selection?
                let took = clock.measure { found = WordFinder.find(at: place, in: app) }
                print("  ", Date().timeIntervalSince1970, found?.text ?? "nil", took)
                try? await Task.sleep(for: .milliseconds(400))
            }
            return
        }
        if ProcessInfo.processInfo.environment["OG_WORDS"] == "elements" {
            var seen: [AXElement] = []
            for y in stride(from: frame.maxY - 14, to: frame.minY, by: -12) {
                for x in stride(from: frame.minX + 4, to: frame.maxX, by: 14) {
                    let point = Screen.flip(CGRect(x: x, y: y, width: 0, height: 0)).origin
                    guard let hit = element.element(at: point), !seen.contains(hit) else { continue }
                    seen.append(hit)
                    let marker = hit.parameterized("AXTextMarkerForPosition", at: point)
                    var line = "   \(hit.role ?? "?") in \(hit.parent?.role ?? "?") \(hit.value?.prefix(30) ?? "nil") at \(point)"
                    line += " frame \(hit.frame ?? .zero) marker \(marker != nil) position \(hit.position(at: point) ?? -1)"
                    for side in ["AXLeftWord", "AXRightWord"] {
                        guard let marker,
                            let word = hit.parameterized("\(side)TextMarkerRangeForTextMarker", marker)
                        else { continue }
                        let text = hit.parameterized("AXStringForTextMarkerRange", word) as? String
                        let bounds = hit.parameterized("AXBoundsForTextMarkerRange", word)
                        line += " | \(side): \(text ?? "nil") \(bounds.map { "\($0)" } ?? "nil")"
                    }
                    let mouse = CGPoint(x: x, y: y)
                    let selection = SelectionReader.selection(in: app, focused: hit)
                    line += " | selection: \(selection.map { "\($0.text.count) \($0.rect ?? .zero)" } ?? "nil")"
                    line += " | found: \(WordFinder.find(at: mouse, in: app)?.text ?? "nil")"
                    if hit.role == kAXStaticTextRole, let text = hit.value {
                        let words = WordSplitter.words(in: text)
                        for word in words.prefix(4) {
                            line += " | \(word.text) \(hit.bounds(for: word.range) ?? .zero)"
                        }
                        if let first = words.first, let last = words.last {
                            line += " | all \(hit.bounds(for: NSUnionRange(first.range, last.range)) ?? .zero)"
                        }
                    }
                    print(line)
                }
            }
            return
        }
        let clock = ContinuousClock()
        var slowest = Duration.zero, total = Duration.zero, count = 0
        var sentences: [String] = []
        for y in stride(from: frame.maxY - 14, to: frame.minY, by: -12) {
            var line: [String] = []
            for x in stride(from: frame.minX + 4, to: frame.maxX, by: 14) {
                var found: Selection?
                let took = clock.measure { found = WordFinder.find(at: CGPoint(x: x, y: y), in: app) }
                slowest = max(slowest, took)
                total += took
                count += 1
                guard let found else { continue }
                if let sentence = found.context, !sentences.contains(sentence) { sentences.append(sentence) }
                let entry = "\(found.text)\(found.context == nil ? "?" : "")"
                if line.last != entry { line.append(entry) }
            }
            if !line.isEmpty { print("  ", line.joined(separator: " ")) }
        }
        for sentence in sentences.prefix(30) { print("    in:", sentence.prefix(120)) }
        print("   \(count) places, \(total / count) each, slowest \(slowest)")
    }

    /// The inside of a field with test text.
    private static func tree(_ element: AXElement, _ depth: Int) {
        let pad = String(repeating: "  ", count: depth + 1)
        let value = element.value
        let children = element.raw(kAXChildrenAttribute) as? [AXUIElement] ?? []
        print("\(pad)\(element.role ?? "?") value: \(value.map { "\"\($0)\"" } ?? "nil") children: \(children.count)",
            "0..5:", element.bounds(for: NSRange(location: 0, length: 5)).map { "\($0)" } ?? "nil",
            "3..5:", element.bounds(for: NSRange(location: 3, length: 2)).map { "\($0)" } ?? "nil")
        if depth == 1 {
            var names: CFArray?
            AXUIElementCopyParameterizedAttributeNames(element.ref, &names)
            print(pad, names as? [String] ?? [])
            let text = (element.value ?? "") as NSString
            for word in ["bende", "Herkez", "olucak", "has"] {
                let range = text.range(of: word)
                guard range.length > 0 else { continue }
                let set = element.setRange(kAXSelectedTextRangeAttribute, range)
                Thread.sleep(forTimeInterval: 0.15)
                print(pad, "select \(word) \(range):", set, element.selectedRange ?? "nil",
                    element.selectedText ?? "nil", element.markerSelection.map { "\($0)" } ?? "nil")
            }
        }
        for child in children { tree(AXElement(child), depth + 1) }
    }

    static func run() async {
        setlinebuf(stdout)
        if let pid = ProcessInfo.processInfo.environment["OG_PID"].flatMap(Int32.init) {
            if ProcessInfo.processInfo.environment["OG_AT"] != nil {
                await card(pid)
            } else if ProcessInfo.processInfo.environment["OG_WORDS"] != nil {
                await words(pid)
            } else {
                await underline(pid)
            }
            print("FIELDTEST DONE")
            return
        }
        guard AXIsProcessTrusted() else {
            print("FIELDTEST needs the accessibility permission")
            return
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { continue }
            let element = AXElement.application(app.processIdentifier)
            Electron.enableAccessibility(for: app, element: element)
            let excluded = Preferences.shared.liveExclusions.contains(app.bundleIdentifier ?? "")
            print("\(app.bundleIdentifier ?? "?")\(excluded ? " (never checked)" : "")")
            var waited = 0
            while element.element(kAXFocusedUIElementAttribute) == nil, waited < 8 {
                waited += 1
                try? await Task.sleep(for: .milliseconds(150))
            }
            if let field = element.element(kAXFocusedUIElementAttribute) {
                print("   focused after \(waited):", app.isActive ? "(in front)" : "")
                describe(field)
            } else {
                print("   no focused element, error \(focusError(element))", app.isActive ? "(in front)" : "")
            }
            guard let window = element.element(kAXFocusedWindowAttribute)
                ?? element.element(kAXMainWindowAttribute)
            else {
                print("   no window")
                continue
            }
            var seen = 0
            let fields = textFields(in: window, depth: 0, seen: &seen)
            print("   \(seen) elements, \(fields.count) text fields in the window")
            for field in fields.prefix(4) {
                print("   - has focus: \(field.bool(kAXFocusedAttribute) ?? false)")
                describe(field)
            }
        }
        print("FIELDTEST DONE")
    }

    private static func focusError(_ app: AXElement) -> Int32 {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(
            app.ref, kAXFocusedUIElementAttribute as CFString, &value).rawValue
    }

    private static func textFields(in element: AXElement, depth: Int, seen: inout Int) -> [AXElement] {
        seen += 1
        guard depth < 50, seen < 4000 else { return [] }
        let role = element.role
        if role == kAXTextAreaRole || role == kAXTextFieldRole { return [element] }
        guard let children = element.raw(kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        var found: [AXElement] = []
        for child in children { found += textFields(in: AXElement(child), depth: depth + 1, seen: &seen) }
        return found
    }

    private static func describe(_ field: AXElement) {
        let settable = field.isSettable(kAXValueAttribute)
        print(
            "   \(field.role ?? "?") \(field.string(kAXSubroleAttribute) ?? "")",
            "settable: \(settable), editable: \(field.isEditableText)")
        guard field.isEditableText || field.selectedRange != nil else { return }
        let length = (field.value as NSString?)?.length
        print(
            "   value: \(length.map(String.init) ?? "nil"), count: \(field.characterCount ?? -1),",
            "cursor: \(field.selectedRange?.location ?? -1), frame: \(field.visibleFrame ?? .null)")
        if let length, length > 0 {
            for range in [NSRange(location: 0, length: 1), NSRange(location: max(0, length - 2), length: 1)] {
                print("   bounds at \(range.location):", field.bounds(for: range).map { "\($0)" } ?? "nil")
            }
        }
    }
}
#endif
