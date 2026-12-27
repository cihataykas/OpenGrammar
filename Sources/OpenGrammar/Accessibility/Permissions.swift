import AppKit
import ApplicationServices
import OpenGrammarCore

/// The two system permissions the app uses, watched so the interface follows along.
@Observable
final class Permissions {
    enum Access { case missing, someApps, allowed }

    static let shared = Permissions()

    /// Where this version of macOS keeps the permission to control other apps.
    private(set) var controlSetting = ControlSetting(on: ProcessInfo.processInfo.operatingSystemVersion)
    private(set) var control = Permissions.currentControl
    private(set) var screenRecording = CGPreflightScreenCaptureAccess()
    var onControlChange: ((Access) -> Void)?
    private var timer: Timer?

    /// Whether the text of other apps can be read, at least of some.
    var accessibility: Bool { control != .missing }

    /// macOS sends no notice when a permission changes, so look now and then.
    func startWatching() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated { Permissions.shared.refresh() }
        }
        timer?.tolerance = 0.5
    }

    func refresh() {
        #if DEBUG
            if isPretending { return }
        #endif
        let access = Self.currentControl
        if access != control {
            control = access
            onControlChange?(access)
        }
        if !screenRecording { screenRecording = CGPreflightScreenCaptureAccess() }
    }

    private static var currentControl: Access {
        guard AXIsProcessTrusted() else { return .missing }
        // This is also true when the user has allowed only some apps.
        guard #available(macOS 27.3, *) else { return .allowed }
        let options =
            [kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications]
            as CFDictionary
        return AXIsProcessTrustedWithOptions(options) ? .allowed : .someApps
    }

    /// Shows the system's own question and lists the app in System Settings. From macOS 27.3
    /// there is no question, and asking only offers the app behind the + in System Settings.
    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func requestScreenRecording() { _ = CGRequestScreenCaptureAccess() }

    /// Leads to the right page under each of its names.
    func openAccessibilitySettings() { open("Privacy_Accessibility") }
    func openScreenRecordingSettings() { open("Privacy_ScreenCapture") }

    private func open(_ pane: String) {
        let url = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    #if DEBUG
        @ObservationIgnored private var isPretending = false

        /// Shows the permission as another version of macOS has it, for pictures.
        func pretend(_ setting: ControlSetting, _ access: Access) {
            isPretending = true
            (controlSetting, control) = (setting, access)
        }

        func stopPretending() {
            isPretending = false
            controlSetting = ControlSetting(on: ProcessInfo.processInfo.operatingSystemVersion)
            control = Self.currentControl
        }
    #endif
}
