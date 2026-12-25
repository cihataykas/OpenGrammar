#if DEBUG
import AppKit
import OpenGrammarCore

/// Opens and closes the panel over whatever is in front and checks that it gets the keyboard.
///
/// It only runs while nobody uses the Mac, and stops at the first key or mouse event.
enum KeyboardTest {
    private static var idle: Double {
        CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    static func run(_ panel: PanelController) async {
        setlinebuf(stdout)
        for _ in 0..<300 where idle < 8 { try? await Task.sleep(for: .milliseconds(100)) }
        guard idle >= 8 else { return print("KEYBOARDTEST SKIPPED, the Mac is in use") }
        Preview.givesKeyboard = true
        defer { Preview.givesKeyboard = false }
        while ModelManager.shared.state == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        var failures = 0
        // How long the panel is open, how long it is closed, and whether there is a selection.
        let rounds: [(open: Int, closed: Int, hasText: Bool)] = [
            (500, 400, true), (300, 20, true), (300, 60, true), (300, 90, true), (300, 110, true),
            (60, 30, true), (120, 80, true), (300, 200, false), (300, 95, true), (300, 105, false),
            (300, 70, true), (900, 100, true), (300, 50, false), (300, 300, true),
        ]
        let screen = NSScreen.main?.visibleFrame ?? .zero
        for (index, round) in rounds.enumerated() {
            guard idle > 1 else { return print("KEYBOARDTEST STOPPED, the Mac is in use") }
            var selection = Selection(
                text: "yarin toplantiya bende geliyorum", origin: .field, context: nil,
                isEditable: true, place: nil)
            selection.rect = CGRect(x: screen.midX - 200, y: screen.midY, width: 200, height: 20)
            panel.show(round.hasText ? selection : nil, action: .correct)
            try? await Task.sleep(for: .milliseconds(round.open))
            let window = NSApp.windows.first { $0 is FloatingPanel && $0.canBecomeKey }
            let editor = window?.firstResponder as? NSTextView
            let system = AXElement(AXUIElementCreateSystemWide()).element(kAXFocusedUIElementAttribute)
            let isOurs = system?.pid == ProcessInfo.processInfo.processIdentifier
            let state = "visible \(window?.isVisible ?? false), alpha \(window?.alphaValue ?? -1), key \(window?.isKeyWindow ?? false), "
                + "cursor \(editor != nil), system \(isOurs)"
            if let window, let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "x", charactersIgnoringModifiers: "x",
                isARepeat: false, keyCode: 7)
            {
                window.sendEvent(event)
            }
            try? await Task.sleep(for: .milliseconds(30))
            let typed = panel.model.input
            let isFine = panel.isOpen && window?.isKeyWindow == true && typed == "x"
            if !isFine { failures += 1 }
            print(isFine ? "PASS" : "FAIL", "round \(index), after \(index == 0 ? 0 : rounds[index - 1].closed) ms closed:", state, "typed \"\(typed)\"")
            panel.close()
            try? await Task.sleep(for: .milliseconds(round.closed))
        }
        print(failures == 0 ? "KEYBOARDTEST OK" : "KEYBOARDTEST \(failures) FAILED")
    }
}
#endif
