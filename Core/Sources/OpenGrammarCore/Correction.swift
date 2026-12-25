import Foundation

/// A checked text with the changes worth making.
public struct Correction: Hashable, Sendable {
    public var original: String
    public var changes: [TextChange]

    public init(original: String, changes: [TextChange]) {
        self.original = original
        self.changes = changes
    }

    public var text: String { TextDiff.apply(changes, to: original) }
    public var isClean: Bool { changes.isEmpty }

    /// Turns a model answer into changes, leaving out what the user's dictionary protects.
    public init(original: String, modelOutput: String, dictionary: PersonalDictionary) {
        var output = OutputCleaner.replacement(modelOutput, for: original)
        if !original.trimmingCharacters(in: .whitespacesAndNewlines).contains("\n") {
            // Everything was on one line, so the answer is too.
            let core = output.trimmingCharacters(in: .whitespacesAndNewlines)
            output = output.replacingOccurrences(
                of: core,
                with: core.replacingOccurrences(
                    of: "[ \\t]*\\n\\s*", with: " ", options: .regularExpression))
        }
        // Models like typographic quotes. Keep the marks the writer uses.
        if !original.contains("’") { output = output.replacingOccurrences(of: "’", with: "'") }
        if !original.contains("“") && !original.contains("”") {
            output = output.replacingOccurrences(of: "“", with: "\"")
                .replacingOccurrences(of: "”", with: "\"")
        }
        self.init(
            original: original,
            changes: TextDiff.changes(from: original, to: output).compactMap(Self.keepingLines)
                .filter { !dictionary.protects($0) })
    }

    /// Line breaks belong to the writer: models like to put every sentence on its own line.
    private static func keepingLines(_ change: TextChange) -> TextChange? {
        let isSpaceOnly = (change.original + change.replacement).allSatisfy(\.isWhitespace)
        if isSpaceOnly, change.original.contains("\n") { return nil }
        guard change.replacement.contains("\n"), !change.original.contains("\n") else { return change }
        var kept = change
        kept.replacement = change.replacement.replacingOccurrences(
            of: "[ \\t]*\\n\\s*", with: " ", options: .regularExpression)
        if change.original.last?.isWhitespace != true {
            while kept.replacement.last?.isWhitespace == true { kept.replacement.removeLast() }
        }
        return kept.replacement == change.original ? nil : kept
    }

    /// Whether a model answer is still the same text with corrections.
    ///
    /// Small models sometimes answer a question, translate or rephrase instead of
    /// correcting. Live checks show nothing in that case rather than a wrong suggestion.
    public static func isPlausible(_ output: String, for original: String) -> Bool {
        let before = normalizedWords(original)
        let after = normalizedWords(OutputCleaner.clean(output, original: original))
        guard !before.isEmpty else { return false }
        guard !after.isEmpty else { return false }
        let a = Array(before.joined())
        let b = Array(after.joined())
        let distance = Double(TextDiff.editDistance(a, b))
        // Very short texts may change relatively more: "naptin" → "ne yaptın".
        let allowed = max(4, Double(max(a.count, b.count)) * 0.35)
        return distance <= allowed
    }

    private static func normalizedWords(_ text: String) -> [String] {
        text.lowercased(with: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
