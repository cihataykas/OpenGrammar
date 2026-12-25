import Foundation
import NaturalLanguage

/// Quick questions about a piece of text that need no model.
public enum TextShape {
    /// A word or a short expression, as opposed to a sentence.
    public static func isSingleTerm(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48, !trimmed.contains(where: \.isNewline) else {
            return false
        }
        if let last = trimmed.last, ".!?…:;".contains(last) { return false }
        return trimmed.split(whereSeparator: \.isWhitespace).count <= 2
    }

    /// Text without a single word in it, such as numbers, symbols or a bare link.
    public static func hasNoWords(_ text: String) -> Bool {
        let withoutLinks = text.replacing(/https?:\/\/\S+|\S+@\S+\.\S+/, with: " ")
        return withoutLinks.unicodeScalars.lazy.filter(CharacterSet.letters.contains).prefix(2).count < 2
    }

    /// The likely language, limited to those the app knows.
    ///
    /// Short Turkish text typed without Turkish letters is often taken for another
    /// language, so the languages the user writes in get a head start.
    public static func language(of text: String, expected: [Language] = []) -> Language? {
        let sample = String(text.prefix(1200))
        guard !hasNoWords(sample) else { return nil }
        let words = sample.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" })

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = Language.allCases.map(\.recognizerLanguage)
        if !expected.isEmpty, words.count < 12 {
            var hints: [NLLanguage: Double] = [:]
            for language in Language.allCases {
                hints[language.recognizerLanguage] = expected.contains(language) ? 0.4 : 0.02
            }
            recognizer.languageHints = hints
        }
        recognizer.processString(sample)

        // Letters that only Turkish uses among the known languages settle it.
        let turkishOnly = sample.filter { "ğĞşŞıİ".contains($0) }.count
        if turkishOnly > 0, turkishOnly * 60 >= sample.count { return .turkish }

        guard let dominant = recognizer.dominantLanguage else { return expected.first }
        return Language.allCases.first { $0.recognizerLanguage == dominant } ?? expected.first
    }
}

extension Language {
    var recognizerLanguage: NLLanguage {
        self == .chinese ? .simplifiedChinese : NLLanguage(rawValue: rawValue)
    }
}
