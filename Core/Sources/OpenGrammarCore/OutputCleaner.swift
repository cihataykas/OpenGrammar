import Foundation

/// Removes what a model sometimes wraps around its answer.
public enum OutputCleaner {
    public static func clean(_ output: String, original: String) -> String {
        var text = output
        for tag in ["<text>", "</text>"] { text = text.replacingOccurrences(of: tag, with: "") }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let core = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("«", "»"), ("`", "`")]
        for (open, close) in pairs
        where text.count > 2 && text.first == open && text.last == close && core.first != open {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// Cleans the output and gives it the leading and trailing white space of the original,
    /// so that replacing a selection never swallows a space or a line break around it.
    public static func replacement(_ output: String, for original: String) -> String {
        let leading = original.prefix(while: \.isWhitespace)
        let trailing = String(original.reversed().prefix(while: \.isWhitespace).reversed())
        let core = TurkishRules.apply(to: clean(output, original: original))
        guard leading.count < original.count else { return original }
        return leading + core + trailing
    }
}
