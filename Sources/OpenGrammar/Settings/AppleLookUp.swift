import AppKit
import IOKit
import SwiftUI

/// The dictionary of macOS, which opens on a firm press of the trackpad. An app cannot
/// turn it off, but it can see that it is on and lead the user to the setting.
@Observable
final class AppleLookUp {
    static let shared = AppleLookUp()

    private(set) var opensOnFirmPress = AppleLookUp.isOn
    #if DEBUG
        /// Stands in for the setting of this Mac in pictures and tests.
        static var pretended: Bool?
    #endif

    /// macOS sends no notice when the setting changes, so look while it is on screen.
    func watch() async {
        while !Task.isCancelled {
            let isOn = Self.isOn
            if isOn != opensOnFirmPress { opensOnFirmPress = isOn }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func openSettings() {
        let url = "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    static var isOn: Bool {
        #if DEBUG
            if let pretended { return pretended }
        #endif
        // Both are only saved once they have been changed.
        let looksUp = flag("com.apple.trackpad.forceClick", in: kCFPreferencesAnyApplication) ?? true
        let ignoresFirmPresses =
            flag("ForceSuppressed", in: "com.apple.AppleMultitouchTrackpad" as CFString) ?? false
        return looksUp && !ignoresFirmPresses && feelsFirmPresses
    }

    static func flag(_ key: String, in domain: CFString) -> Bool? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let value = CFPreferencesCopyValue(
            key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (value as? NSNumber)?.boolValue
    }

    /// Whether a trackpad is connected that knows how firmly it is pressed.
    private static var feelsFirmPresses: Bool {
        var devices: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &devices)
                == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(devices) }
        while case let device = IOIteratorNext(devices), device != 0 {
            defer { IOObjectRelease(device) }
            let value = IORegistryEntryCreateCFProperty(
                device, "ForceSupported" as CFString, kCFAllocatorDefault, 0)
            if value?.takeRetainedValue() as? Bool == true { return true }
        }
        return false
    }
}

/// Explains why the dictionary of macOS opens, and leaves the choice to the user.
struct AppleLookUpNote: View {
    private var preferences: Preferences { .shared }

    static var isNeeded: Bool {
        Preferences.shared.looksUpOnHold && !Preferences.shared.keepsAppleLookUp
            && AppleLookUp.shared.opensOnFirmPress
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("A firm press opens Apple's dictionary")
                Text("Hold a word with a light press to see its meaning in OpenGrammar. With a firm press, macOS opens its own dictionary. If you don't need that one, set “Look up & data detectors” to Off in the Trackpad settings.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Open Trackpad Settings…") { AppleLookUp.shared.openSettings() }
                Button("Keep Both") { preferences.keepsAppleLookUp = true }
            }
        }
        .padding(.vertical, 2)
    }
}
