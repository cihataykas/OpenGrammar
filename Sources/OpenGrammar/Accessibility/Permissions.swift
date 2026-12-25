import AppKit
import ApplicationServices

/// The two system permissions the app uses, watched so the interface follows along.
@Observable
final class Permissions {
    static let shared = Permissions()

    private(set) var accessibility = AXIsProcessTrusted()
    private(set) var screenRecording = CGPreflightScreenCaptureAccess()
    var onAccessibilityChange: ((Bool) -> Void)?
    private var timer: Timer?

    /// macOS sends no notice when a permission changes, so look now and then.
    func startWatching() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated { Permissions.shared.refresh() }
        }
        timer?.tolerance = 0.5
    }

    func refresh() {
        let trusted = AXIsProcessTrusted()
        if trusted != accessibility {
            accessibility = trusted
            onAccessibilityChange?(trusted)
        }
        if !screenRecording { screenRecording = CGPreflightScreenCaptureAccess() }
    }

    /// Shows the system's own question and lists the app in System Settings.
    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func requestScreenRecording() { _ = CGRequestScreenCaptureAccess() }

    func openAccessibilitySettings() { open("Privacy_Accessibility") }
    func openScreenRecordingSettings() { open("Privacy_ScreenCapture") }

    private func open(_ pane: String) {
        let url = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }
}
