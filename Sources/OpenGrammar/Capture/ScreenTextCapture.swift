import AppKit
import OpenGrammarCore
import ScreenCaptureKit
import SwiftUI
import Vision

/// Lets the user drag a frame over any part of the screen and reads the text in it.
final class ScreenTextCapture {
    private(set) var windows: [NSWindow] = []

    private var previousApp: NSRunningApplication?

    var isActive: Bool { !windows.isEmpty }

    /// - Parameter finish: gets the text and where it was, or `nil` if there was none.
    func start(finish: @escaping (String?, CGRect) -> Void) {
        guard windows.isEmpty else { return }
        windows = NSScreen.screens.map { screen in
            CaptureWindow(screen: screen) { [weak self] rect in
                self?.stop()
                guard let rect else { return }
                Task { finish(await Self.readText(in: rect), rect) }
            }
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        #if DEBUG
        if !Preview.isActive { NSApp.activate() }
        #else
        NSApp.activate()
        #endif
        windows.forEach { $0.orderFrontRegardless() }
        (windows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? windows.first)?.makeKey()
        NSCursor.crosshair.push()
    }

    private func stop() {
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows = []
        // The user goes on where they were.
        if previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp?.activate()
        }
        previousApp = nil
    }

    private static func readText(in rect: CGRect) async -> String? {
        // Our dimmed windows must be gone from the picture first.
        try? await Task.sleep(for: .milliseconds(80))
        do {
            let image = try await SCScreenshotManager.captureImage(in: Screen.flip(rect))
            return try await recognize(image)
        } catch {
            Log.app.error("Screen text: \(error.localizedDescription)")
            return nil
        }
    }

    static func recognize(_ image: CGImage) async throws -> String? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let wanted = Preferences.shared.expectedLanguages.map(\.rawValue)
        let supported = request.supportedRecognitionLanguages
        let first = wanted.compactMap { code in
            supported.first { $0.languageCode?.identifier == code }
        }
        if !first.isEmpty { request.recognitionLanguages = first }
        let lines = try await request.perform(on: image)
            .compactMap { $0.topCandidates(1).first?.string }
        let text = LineJoiner.join(lines)
        return text.isBlank ? nil : text
    }
}

private final class CaptureWindow: NSPanel {
    init(screen: NSScreen, done: @escaping (CGRect?) -> Void) {
        super.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
        contentView = CaptureView(done: done)
    }

    override var canBecomeKey: Bool { true }
}

private final class CaptureView: NSView {
    private let done: (CGRect?) -> Void
    private var start: CGPoint?
    private var frameRect: CGRect = .zero

    init(done: @escaping (CGRect?) -> Void) {
        self.done = done
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.28).setFill()
        bounds.fill()
        guard frameRect.width > 0 else { return }
        let path = NSBezierPath(roundedRect: frameRect, xRadius: 10, yRadius: 10)
        NSGraphicsContext.current?.compositingOperation = .copy
        NSColor.clear.setFill()
        path.fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil) }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let point = convert(event.locationInWindow, from: nil)
        frameRect = CGRect(
            x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x),
            height: abs(point.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard frameRect.width > 8, frameRect.height > 8, let window else {
            done(nil)
            return
        }
        done(window.convertToScreen(convert(frameRect, to: nil)))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { done(nil) }
    }
}
