import SwiftUI

/// A borderless window that floats over the app the user is in without taking its place.
final class FloatingPanel: NSPanel {
    private let takesKeyboard: Bool
    /// Counts how often the panel was shown, so that an old farewell does not hide it again.
    private var showings = 0

    init(takesKeyboard: Bool) {
        self.takesKeyboard = takesKeyboard
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovableByWindowBackground = takesKeyboard
        becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }

    /// Shows only what the view needs, and stays above it when it grows.
    func host(_ view: some View) {
        // Buttons in a window without the keyboard would be grey, as if they were off.
        #if DEBUG
        // Pictures show the panel as it looks when it has the keyboard.
        let takesKeyboard = takesKeyboard && (!Preview.isActive || Preview.givesKeyboard)
        #endif
        let root = takesKeyboard ? AnyView(view) : AnyView(view.environment(\.appearsActive, true))
        let hosting = FirstClickHostingView(rootView: root)
        hosting.sizingOptions = []
        contentView = hosting
    }

    func fadeIn() {
        showings += 1
        alphaValue = 0
        #if DEBUG
        let takesKeyboard = takesKeyboard && (!Preview.isActive || Preview.givesKeyboard)
        #endif
        if takesKeyboard { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().alphaValue = 1
        }
    }

    /// Gone at once for the keyboard, faded for the eye.
    func fadeOut(then finish: (@MainActor @Sendable () -> Void)? = nil) {
        guard isVisible else {
            finish?()
            return
        }
        let showing = showings
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                if self.showings == showing { self.orderOut(nil) }
                finish?()
            }
        }
    }
}

/// Buttons react to the first click although the panel's app is never the active one.
private final class FirstClickHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A short message that goes away by itself.
enum Toast {
    private static var panel: FloatingPanel?
    private static var hide: Task<Void, Never>?

    static func show(_ message: String) {
        hide?.cancel()
        let panel = self.panel ?? FloatingPanel(takesKeyboard: false)
        self.panel = panel
        panel.ignoresMouseEvents = true
        let view = Text(message)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 18)
            .frame(height: 40)
            .glassEffect(.regular, in: .capsule)
            .fixedSize()
            .padding(Style.shadowMargin)
        let size = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 600, height: 200))
        panel.host(view)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrame(
                CGRect(
                    x: area.midX - size.width / 2, y: area.minY + 60, width: size.width,
                    height: size.height), display: true)
        }
        panel.fadeIn()
        hide = Task {
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { panel.fadeOut() }
        }
    }
}
