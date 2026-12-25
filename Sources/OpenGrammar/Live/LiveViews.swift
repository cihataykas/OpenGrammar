import AppKit
import OpenGrammarCore
import SwiftUI

/// Draws underlines over another app's text. Clicks go straight through.
final class UnderlineOverlay {
    struct Mark: Hashable {
        /// The marked word, in AppKit screen coordinates.
        var rect: CGRect
        var change: TextChange
    }

    private let panel = FloatingPanel(takesKeyboard: false)
    private let view = UnderlineView()

    init() {
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.contentView = view
    }

    func show(_ marks: [Mark], over area: CGRect) {
        guard !marks.isEmpty else {
            hide()
            return
        }
        // A little larger, as the line under the last row sits below the text.
        let frame = area.insetBy(dx: -4, dy: -6)
        panel.setFrame(frame, display: false)
        view.marks = marks.map { mark in
            Mark(rect: mark.rect.offsetBy(dx: -frame.minX, dy: -frame.minY), change: mark.change)
        }
        view.needsDisplay = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    /// Marks the word under the mouse more clearly.
    func highlight(_ change: TextChange?) {
        guard view.highlighted != change else { return }
        view.highlighted = change
        view.needsDisplay = true
    }

    func hide() { panel.orderOut(nil) }
}

private final class UnderlineView: NSView {
    var marks: [UnderlineOverlay.Mark] = []
    var highlighted: TextChange?

    override func draw(_ dirtyRect: NSRect) {
        for mark in marks {
            let color: NSColor = mark.change.kind == .spelling ? .systemRed : .systemBlue
            color.withAlphaComponent(mark.change == highlighted ? 0.28 : 0.12).setFill()
            NSBezierPath(roundedRect: mark.rect.insetBy(dx: -2, dy: 0), xRadius: 4, yRadius: 4).fill()
            color.withAlphaComponent(0.85).setFill()
            let line = CGRect(
                x: mark.rect.minX, y: mark.rect.minY - 1.5, width: mark.rect.width, height: 3)
            NSBezierPath(roundedRect: line, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

/// The suggestion that appears when the mouse rests on an underlined word.
final class IssueCard {
    /// The mouse button went down on the correction, and came up again.
    var onPress: ((TextChange) -> Void)?
    var onRelease: (() -> Void)?
    var onApply: ((TextChange) -> Void)?
    var onIgnore: ((TextChange) -> Void)?
    var onLearn: ((TextChange) -> Void)?

    private let panel = FloatingPanel(takesKeyboard: false)

    var isVisible: Bool { panel.isVisible && panel.alphaValue > 0 }

    func contains(_ point: CGPoint) -> Bool {
        let margin = Style.shadowMargin - 6
        return isVisible && panel.frame.insetBy(dx: margin, dy: margin).contains(point)
    }

    func show(_ change: TextChange, below rect: CGRect) {
        let view = IssueCardView(
            change: change,
            press: { [weak self] isDown in
                if isDown { self?.onPress?(change) } else { self?.onRelease?() }
            },
            apply: { [weak self] in self?.onApply?(change) },
            ignore: { [weak self] in self?.close { $0.onIgnore?(change) } },
            learn: { [weak self] in self?.close { $0.onLearn?(change) } })
        let size = NSHostingController(rootView: view)
            .sizeThatFits(in: CGSize(width: 460, height: 400))
        panel.host(view)
        let margin = Style.shadowMargin
        var origin = CGPoint(x: rect.minX - margin - 8, y: rect.minY - size.height + margin - 5)
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        if let area = screen?.visibleFrame {
            origin.x = min(max(origin.x, area.minX - margin + 6), area.maxX - size.width + margin - 6)
            if origin.y + margin < area.minY { origin.y = rect.maxY - margin + 5 }
        }
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.fadeIn()
    }

    private func close(then act: (IssueCard) -> Void) {
        hide()
        act(self)
    }

    func hide() { if panel.isVisible { panel.fadeOut() } }

    #if DEBUG
    /// Clicks on the correction, or lets the button go somewhere else.
    func click(holding time: Duration, slipping: Bool = false) async {
        let size = panel.frame.size
        let inset = Style.shadowMargin + 14
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ).map(panel.sendEvent)
        }
        let button = CGPoint(x: inset + 24, y: size.height - inset - 16)
        send(.leftMouseDown, button)
        try? await Task.sleep(for: time)
        let end = slipping ? CGPoint(x: button.x, y: button.y - 300) : button
        if slipping { send(.leftMouseDragged, end) }
        send(.leftMouseUp, end)
    }
    #endif
}

private struct IssueCardView: View {
    var change: TextChange
    var press: (_ isDown: Bool) -> Void
    var apply: () -> Void
    var ignore: () -> Void
    var learn: () -> Void
    @State private var isPressed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: apply) {
                HStack(spacing: 8) {
                    Text(change.original.trimmingCharacters(in: .whitespaces))
                        .strikethrough().opacity(0.75)
                    Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold))
                        .opacity(0.75)
                    if change.replacement.isBlank {
                        Text("Remove").fontWeight(.semibold)
                    } else {
                        Text(change.replacement.trimmingCharacters(in: .whitespaces))
                            .fontWeight(.semibold)
                    }
                }
                .font(.system(size: 14))
                .lineLimit(3)
                .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed { press(true) }
                        isPressed = true
                    }
                    .onEnded { _ in
                        isPressed = false
                        // The button has its turn first.
                        Task { press(false) }
                    }
            )
            .accessibilityLabel("Replace with \(change.replacement)")
            HStack(spacing: 6) {
                Button("Ignore", action: ignore)
                if canLearn { Button("Add to dictionary", action: learn) }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .buttonBorderShape(.capsule)
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: Style.cardRadius))
        .frame(maxWidth: 400)
        .fixedSize()
        .padding(Style.shadowMargin)
    }

    private var canLearn: Bool {
        change.kind != .punctuation && !change.original.contains(where: \.isWhitespace)
    }
}

/// How many mistakes the field has. A click opens the panel with all of them.
final class IssueBadge {
    var onOpen: (() -> Void)?

    private let panel = FloatingPanel(takesKeyboard: false)
    private var shown: Int?

    init() { panel.level = .floating }

    func show(count: Int, in area: CGRect) {
        let view = Button { [weak self] in
            self?.onOpen?()
        } label: {
            HStack(spacing: 5) {
                LogoMark().frame(width: 15)
                Text(count, format: .number).monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
        .padding(Style.shadowMargin)
        .accessibilityLabel("\(count) corrections")

        let size = NSHostingController(rootView: view)
            .sizeThatFits(in: CGSize(width: 200, height: 100))
        if shown != count || !panel.isVisible { panel.host(view) }
        let margin = Style.shadowMargin
        // Inside the corner of large fields, next to small ones.
        let isSmall = area.height < 60
        let origin = CGPoint(
            x: isSmall ? area.maxX - margin + 4 : area.maxX - size.width + margin - 10,
            y: isSmall ? area.midY - size.height / 2 : area.minY - margin + 8)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        if shown == nil || !panel.isVisible { panel.fadeIn() }
        shown = count
    }

    func hide() {
        shown = nil
        if panel.isVisible { panel.fadeOut() }
    }
}
