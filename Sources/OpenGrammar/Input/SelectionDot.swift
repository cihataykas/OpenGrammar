import AppKit
import SwiftUI

/// A small glass dot next to text that was just selected with the mouse.
/// A click on it opens the panel, so the keyboard is not needed at all.
final class SelectionDot {
    var onOpen: ((Selection) -> Void)?
    /// Whether the panel is open, in which case the dot stays away.
    var isBusy: () -> Bool = { false }

    private let panel = FloatingPanel(takesKeyboard: false)
    private var monitors: [Any] = []
    private var pressedAt: CGPoint = .zero
    private var selection: Selection?
    private var pending: Task<Void, Never>?

    private static let size: CGFloat = 30
    private static var windowSize: CGFloat { size + Style.shadowMargin * 2 }

    func start() {
        guard monitors.isEmpty else { return }
        let view = DotView { [weak self] in self?.open() }
            .frame(width: Self.size, height: Self.size)
            .padding(Style.shadowMargin)
        panel.host(view)
        let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .keyDown, .scrollWheel]
        ) { [weak self] event in
            self?.handle(event)
        }
        monitors = [monitor].compactMap(\.self)
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        hide()
    }

    func hide() {
        pending?.cancel()
        pending = nil
        selection = nil
        if panel.isVisible { panel.fadeOut() }
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            pressedAt = NSEvent.mouseLocation
            hide()
        case .leftMouseUp:
            let mouse = NSEvent.mouseLocation
            let distance = hypot(mouse.x - pressedAt.x, mouse.y - pressedAt.y)
            // Selected by dragging, by a double or triple click, or by a click with ⇧.
            guard distance > 5 || event.clickCount >= 2 || event.modifierFlags.contains(.shift)
            else { return }
            look(at: mouse)
        default:
            if selection != nil || pending != nil { hide() }
        }
    }

    private func look(at mouse: CGPoint) {
        pending?.cancel()
        pending = Task {
            // Apps update their selection just after the button is released.
            try? await Task.sleep(for: .milliseconds(180))
            await TextReplacer.finishPasting()
            guard !Task.isCancelled, !isBusy(),
                let app = NSWorkspace.shared.frontmostApplication,
                app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                let found = SelectionReader.selection(
                    in: app, focused: SelectionReader.focusedElement(in: app)),
                found.text.count >= 2, found.text.contains(where: \.isLetter)
            else {
                pending = nil
                return
            }
            show(found, at: mouse)
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { hide() }
        }
    }

    private func show(_ found: Selection, at mouse: CGPoint) {
        selection = found
        var center = CGPoint(x: mouse.x + 20, y: mouse.y - 22)
        let area = NSScreen.screens.first { $0.frame.contains(mouse) }?.visibleFrame
        if let area {
            center.x = min(max(center.x, area.minX + 20), area.maxX - 20)
            if center.y < area.minY + 20 { center.y = mouse.y + 22 }
        }
        let side = Self.windowSize
        panel.setFrame(
            CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side),
            display: true)
        panel.fadeIn()
    }

    private func open() {
        guard let selection else { return }
        hide()
        onOpen?(selection)
    }
}

private struct DotView: View {
    var action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            LogoMark()
                .frame(width: 17)
                .offset(y: 0.5)
                .foregroundStyle(isHovered ? Color.accentColor : Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .circle)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Open OpenGrammar")
    }
}
