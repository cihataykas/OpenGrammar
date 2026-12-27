import Foundation

/// The setting that lets an app read and change the text of others. Its name and the way to
/// give it depend on the version of macOS.
public enum ControlSetting: Sendable, CaseIterable {
    /// Up to macOS 26.
    case accessibility
    /// macOS 27.0 to 27.2.
    case deviceControl
    /// From macOS 27.3. An app can no longer ask: the user has to add it, for every app or
    /// only for some.
    case protectionOverride

    public init(on version: OperatingSystemVersion) {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): self = .accessibility
        case (27, ..<3): self = .deviceControl
        default: self = .protectionOverride
        }
    }
}
