import Foundation

/// How a text should sound after a rewrite.
public enum Tone: String, CaseIterable, Codable, Sendable, Identifiable {
    case formal, neutral, casual, concise

    public var id: String { rawValue }
}

/// Languages the app offers for translation and explanations.
public enum Language: String, CaseIterable, Codable, Sendable, Identifiable {
    case turkish = "tr"
    case english = "en"
    case german = "de"
    case french = "fr"
    case spanish = "es"
    case italian = "it"
    case portuguese = "pt"
    case dutch = "nl"
    case russian = "ru"
    case arabic = "ar"
    case japanese = "ja"
    case korean = "ko"
    case chinese = "zh"

    public var id: String { rawValue }

    /// English name, used inside prompts.
    public var promptName: String {
        switch self {
        case .turkish: "Turkish"
        case .english: "English"
        case .german: "German"
        case .french: "French"
        case .spanish: "Spanish"
        case .italian: "Italian"
        case .portuguese: "Portuguese"
        case .dutch: "Dutch"
        case .russian: "Russian"
        case .arabic: "Arabic"
        case .japanese: "Japanese"
        case .korean: "Korean"
        case .chinese: "Simplified Chinese"
        }
    }

    public var locale: Locale { Locale(identifier: rawValue) }

    /// Name shown in the interface, in the interface's own language.
    public func displayName(in locale: Locale = .current) -> String {
        let name = locale.localizedString(forLanguageCode: rawValue) ?? promptName
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    /// The first system language the app knows, or English.
    public static func systemDefault(_ preferred: [String] = Locale.preferredLanguages) -> Language {
        for identifier in preferred {
            let code = Locale(identifier: identifier).language.languageCode?.identifier ?? identifier
            if let match = Language(rawValue: code) { return match }
        }
        return .english
    }
}

/// Everything the model can be asked to do with a piece of text.
public enum WritingAction: Hashable, Sendable {
    /// Fix mistakes and change nothing else.
    case correct
    /// Rewrite in another tone, same language.
    case rewrite(Tone)
    case translate(to: Language)
    /// Explain a word or a passage, answering in the given language.
    case explain(in: Language)
    /// A free question or instruction about the text.
    case ask(String, answerIn: Language)

    /// Whether the result can take the place of the selected text.
    public var producesReplacement: Bool {
        switch self {
        case .correct, .rewrite, .translate: true
        case .explain, .ask: false
        }
    }

    /// Whether showing the result as changes against the original makes sense.
    public var showsChanges: Bool { self == .correct }
}
