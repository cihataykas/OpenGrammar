import Foundation
import OpenGrammarCore
import ServiceManagement

/// Everything the user can set, saved as it changes.
@Observable
final class Preferences {
    static let shared = Preferences()

    var trigger: Trigger { didSet { save(trigger, "trigger") } }
    /// The language of explanations and of translations from other languages.
    var nativeLanguage: Language { didSet { save(nativeLanguage, "nativeLanguage") } }
    /// Where the user's own language is translated to.
    var secondLanguage: Language { didSet { save(secondLanguage, "secondLanguage") } }
    var showsSelectionDot: Bool { didSet { save(showsSelectionDot, "showsSelectionDot") } }
    var looksUpOnHold: Bool { didSet { save(looksUpOnHold, "looksUpOnHold") } }
    /// The user knows that a firm press opens the dictionary of macOS and wants it that way.
    var keepsAppleLookUp: Bool { didSet { save(keepsAppleLookUp, "keepsAppleLookUp") } }
    var checksWhileTyping: Bool { didSet { save(checksWhileTyping, "checksWhileTyping") } }
    /// Apps and sites without live checks.
    var liveExclusions: Set<String> { didSet { save(liveExclusions, "liveExclusions") } }
    var tones: ToneRules { didSet { save(tones, "tones") } }
    var dictionary: PersonalDictionary { didSet { save(dictionary, "dictionary") } }
    var finishedOnboarding: Bool { didSet { save(finishedOnboarding, "finishedOnboarding") } }

    static let defaultExclusions: Set<String> = [
        // Code and commands are not prose.
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.apple.dt.Xcode",
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
        "com.jetbrains.intellij", "com.sublimetext.4",
        // Secrets.
        "com.1password.1password", "com.bitwarden.desktop", "com.apple.Passwords",
        "com.apple.keychainaccess",
        // Its search field is not a place to write.
        "com.apple.Spotlight", "com.apple.finder",
    ]

    var expectedLanguages: [Language] {
        nativeLanguage == secondLanguage ? [nativeLanguage] : [nativeLanguage, secondLanguage]
    }

    var opensAtLogin: Bool {
        get {
            access(keyPath: \.opensAtLogin)
            return SMAppService.mainApp.status == .enabled
        }
        set {
            withMutation(keyPath: \.opensAtLogin) {
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    Log.app.error("Login item: \(error.localizedDescription)")
                }
            }
        }
    }

    private init() {
        let native = Language.systemDefault()
        trigger = Self.load("trigger") ?? .doubleTap(.shift)
        nativeLanguage = Self.load("nativeLanguage") ?? native
        secondLanguage = Self.load("secondLanguage") ?? (native == .english ? .turkish : .english)
        showsSelectionDot = Self.load("showsSelectionDot") ?? true
        looksUpOnHold = Self.load("looksUpOnHold") ?? true
        keepsAppleLookUp = Self.load("keepsAppleLookUp") ?? false
        checksWhileTyping = Self.load("checksWhileTyping") ?? true
        liveExclusions = Self.load("liveExclusions") ?? Self.defaultExclusions
        tones = Self.load("tones") ?? ToneRules()
        dictionary = Self.load("dictionary") ?? PersonalDictionary()
        finishedOnboarding = Self.load("finishedOnboarding") ?? false
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
