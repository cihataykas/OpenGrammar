import AppKit
import Carbon.HIToolbox
import OpenGrammarCore

/// How the user opens the panel from the keyboard.
enum Trigger: Codable, Hashable {
    enum Modifier: String, Codable, CaseIterable, Identifiable {
        case control, option, command, shift
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .command: "⌘"
            case .shift: "⇧"
            }
        }

        /// What the user presses. Of the two ⇧ keys only the left one counts.
        var tapLabel: String {
            self == .shift ? String(localized: "Left ⇧ ⇧") : "\(symbol) \(symbol)"
        }

        var flag: NSEvent.ModifierFlags {
            switch self {
            case .control: .control
            case .option: .option
            case .command: .command
            case .shift: .shift
            }
        }
    }

    case doubleTap(Modifier)
    case shortcut(keyCode: UInt32, modifiers: UInt, label: String)

    var label: String {
        switch self {
        case .doubleTap(let modifier): modifier.tapLabel
        case .shortcut(_, _, let label): label
        }
    }
}

/// Listens for the trigger everywhere.
final class TriggerMonitor {
    var onTrigger: (() -> Void)?

    private var monitors: [Any] = []
    private var detector = DoubleTapDetector()
    private var isDown = false
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func start(_ trigger: Trigger) {
        stop()
        switch trigger {
        case .doubleTap(let modifier): watch(modifier)
        case .shortcut(let keyCode, let modifiers, _):
            register(keyCode, NSEvent.ModifierFlags(rawValue: modifiers))
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        detector = DoubleTapDetector()
        isDown = false
    }

    private func watch(_ modifier: Trigger.Modifier) {
        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel,
        ]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event, modifier)
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event, modifier)
            return event
        }
        monitors = [global, local].compactMap(\.self)
    }

    func handle(_ event: NSEvent, _ modifier: Trigger.Modifier) {
        guard event.type == .flagsChanged else {
            if !Keyboard.isOurs(event) { detector.otherInput() }
            return
        }
        // The right ⇧ sets the same flag as the left one.
        if modifier == .shift, event.keyCode == kVK_RightShift {
            detector.otherInput()
            isDown = false
            return
        }
        let flags = event.modifierFlags.intersection([.control, .option, .command, .shift])
        let down = flags.contains(modifier.flag)
        let others = !flags.subtracting(modifier.flag).isEmpty
        guard others || down != isDown else { return }
        isDown = down
        if detector.modifierChanged(isDown: down, othersDown: others, at: event.timestamp) {
            onTrigger?()
        }
    }

    // MARK: Shortcuts

    private static var active: TriggerMonitor?

    private func register(_ keyCode: UInt32, _ modifiers: NSEvent.ModifierFlags) {
        Self.active = self
        if handler == nil {
            var type = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, _, _ in
                    MainActor.assumeIsolated { TriggerMonitor.active?.onTrigger?() }
                    return noErr
                }, 1, &type, nil, &handler)
        }
        var carbon: UInt32 = 0
        if modifiers.contains(.command) { carbon |= UInt32(cmdKey) }
        if modifiers.contains(.option) { carbon |= UInt32(optionKey) }
        if modifiers.contains(.control) { carbon |= UInt32(controlKey) }
        if modifiers.contains(.shift) { carbon |= UInt32(shiftKey) }
        let id = EventHotKeyID(signature: 0x4F47_4D52, id: 1)
        let status = RegisterEventHotKey(
            keyCode, carbon, id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { Log.app.error("Shortcut could not be registered: \(status)") }
    }
}
