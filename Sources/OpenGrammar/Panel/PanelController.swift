import AppKit
import OpenGrammarCore
import SwiftUI

/// Opens the panel next to the text, keeps it on screen, and handles its keys.
final class PanelController {
    let model = PanelModel()
    var onShow: (() -> Void)?

    private let panel = FloatingPanel(takesKeyboard: true)
    private var keys: Any?
    private var clicks: Any?
    private var placement = Placement(anchor: .zero)
    private var isOpening = false

    var isOpen: Bool { panel.isVisible && panel.alphaValue > 0 }

    init() {
        model.onClose = { [weak self] in self?.close() }
    }

    /// The trigger: opens the panel for the current selection, or closes it.
    func toggle() {
        if isOpen {
            close()
            return
        }
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                show(try await SelectionReader.read())
            } catch {
                Toast.show(String(localized: "Password fields are never read"))
            }
        }
    }

    func show(_ selection: Selection?, action: WritingAction? = nil, notice: String? = nil) {
        onShow?()
        placement = Placement(nextTo: selection?.rect)
        model.open(selection, action: action, notice: notice)
        panel.host(
            PanelView(model: model) { [weak self] size in self?.resize(to: size) })
        panel.setFrame(
            placement.frame(
                for: CGSize(width: PanelView.width + Style.shadowMargin * 2, height: 300)),
            display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.fadeIn()
        startListening()
    }

    func close() {
        stopListening()
        // The keyboard goes back to the app right away, the picture fades.
        panel.fadeOut { [weak self] in
            guard let self, !self.panel.isVisible else { return }
            self.model.reset()
        }
        panel.resignKey()
    }

    private func resize(to size: CGSize) {
        // Leave room for a longer result before choosing the side.
        guard placement.resize(to: size, room: 340) else { return }
        panel.setFrame(placement.frame(for: size), display: true)
    }

    // MARK: - Keys and clicks

    private func startListening() {
        stopListening()
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            #if DEBUG
            if Preview.isActive { return }
            #endif
            self?.close()
        }
    }

    private func stopListening() {
        [keys, clicks].compactMap(\.self).forEach(NSEvent.removeMonitor)
        keys = nil
        clicks = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        // Leave keys alone while an input method is composing a character.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (event.keyCode, flags) {
        case (53, []):
            close()
        case (48, []):
            model.nextTone()
        case (48, .shift):
            model.nextTone(backwards: true)
        case (36, []), (76, []):
            model.confirm()
        case (36, .command), (76, .command):
            model.replace()
        case (_, .command) where event.charactersIgnoringModifiers == "c":
            // ⌘C copies the result unless some text in a field is selected.
            if let editor = panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 {
                return false
            }
            guard model.phase == .done else { return false }
            model.copyAndClose()
        case (_, .command):
            return edit(event)
        default:
            return false
        }
        return true
    }

    /// The app has no Edit menu while it stays in the background, so the usual shortcuts
    /// have to be passed on by hand.
    private func edit(_ event: NSEvent) -> Bool {
        let action: Selector? = switch event.charactersIgnoringModifiers {
        case "v": #selector(NSText.paste(_:))
        case "x": #selector(NSText.cut(_:))
        case "a": #selector(NSText.selectAll(_:))
        case "z": Selector(("undo:"))
        default: nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}
