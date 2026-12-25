import AppKit
import Carbon.HIToolbox

/// Sends ⌘C and ⌘V to the app in front, on any keyboard layout.
enum Keyboard {
    #if DEBUG
        /// Takes the key press instead of the app in front, for a test in the background.
        static var stand: ((Character) -> Void)?
    #endif

    static func pressCommand(_ letter: Character) {
        #if DEBUG
            if let stand { return stand(letter) }
        #endif
        let source = CGEventSource(stateID: .combinedSessionState)
        let code = keyCode(for: letter)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: marker)
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// Marks our own key presses so that our monitors can leave them alone.
    static let marker: Int64 = 0x4F47

    static func isOurs(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == marker
    }

    private static func keyCode(for letter: Character) -> CGKeyCode {
        let fallback = CGKeyCode(letter == "c" ? kVK_ANSI_C : kVK_ANSI_V)
        guard
            let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> CGKeyCode in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return fallback
            }
            // The letter as typed with ⌘ held, which some layouts treat differently.
            for code in 0..<UInt16(128) {
                var dead: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8) & 0xFF,
                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead,
                    characters.count, &length, &characters)
                if status == noErr, length == 1,
                    String(utf16CodeUnits: characters, count: 1) == String(letter)
                {
                    return code
                }
            }
            return fallback
        }
    }
}
