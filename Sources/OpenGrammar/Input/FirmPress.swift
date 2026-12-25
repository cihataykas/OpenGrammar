import AppKit

/// Notices the second, deeper click of a trackpad in any app. Event monitors are not told
/// how firmly it is pressed, only an event tap is.
final class FirmPress {
    var onPress: (() -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() {
        guard tap == nil else { return }
        // Pressure arrives as a kind of gesture.
        let gestures = CGEventMask(1) << NSEvent.EventType.gesture.rawValue
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: gestures,
            callback: { _, type, event, info in
                if type.rawValue == NSEvent.EventType.gesture.rawValue, let info {
                    let listener = Unmanaged<FirmPress>.fromOpaque(info).takeUnretainedValue()
                    MainActor.assumeIsolated { listener.handle(event) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return Log.lookup.error("No event tap for firm presses") }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        isListening = false
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap.map(CFMachPortInvalidate)
        (tap, source) = (nil, nil)
    }

    /// Every touch of the trackpad sends gestures, so listen only while the button is down.
    var isListening = false {
        didSet { if let tap { CGEvent.tapEnable(tap: tap, enable: isListening) } }
    }

    private func handle(_ event: CGEvent) {
        guard isListening, let event = NSEvent(cgEvent: event), event.type == .pressure,
            event.stage >= 2
        else { return }
        isListening = false
        onPress?()
    }
}
