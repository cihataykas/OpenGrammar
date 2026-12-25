import Foundation
import NaturalLanguage

public struct TextSpan: Hashable, Sendable {
    /// UTF-16 range in the full text.
    public var range: NSRange
    public var text: String

    public init(range: NSRange, text: String) {
        self.range = range
        self.text = text
    }
}

public enum SentenceSplitter {
    /// Sentences without the white space around them. A line break always ends a sentence.
    public static func sentences(in text: String) -> [TextSpan] {
        let source = text as NSString
        var spans: [TextSpan] = []
        let tokenizer = NLTokenizer(unit: .sentence)

        source.enumerateSubstrings(
            in: NSRange(location: 0, length: source.length), options: .byParagraphs
        ) { paragraph, paragraphRange, _, _ in
            guard let paragraph, !paragraph.isEmpty else { return }
            tokenizer.string = paragraph
            tokenizer.enumerateTokens(in: paragraph.startIndex..<paragraph.endIndex) { range, _ in
                let sentence = paragraph[range]
                let trimmed = sentence.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return true }
                let lead = sentence.prefix(while: \.isWhitespace).utf16.count
                let start = NSRange(range, in: paragraph).location
                spans.append(
                    TextSpan(
                        range: NSRange(
                            location: paragraphRange.location + start + lead,
                            length: trimmed.utf16.count),
                        text: trimmed))
                return true
            }
        }
        return spans
    }

    /// Sentences worth a grammar check while typing.
    ///
    /// - Parameter cursor: the sentence being written is left alone until it ends or the
    ///   writer pauses; pass `nil` to include it.
    public static func checkable(in text: String, cursor: Int?) -> [TextSpan] {
        sentences(in: text).filter { span in
            guard span.range.length >= 4, span.range.length <= 700 else { return false }
            guard !TextShape.hasNoWords(span.text), !looksLikeCode(span.text) else { return false }
            if let cursor, isBeingWritten(span, cursor: cursor) { return false }
            return true
        }
    }

    /// Whether the cursor is in a sentence that has no end yet.
    public static func isBeingWritten(_ span: TextSpan, cursor: Int) -> Bool {
        guard cursor > span.range.location, cursor <= NSMaxRange(span.range) else { return false }
        return span.text.last.map { !".!?…".contains($0) } ?? true
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let marks = text.filter { "{}[]<>=;$|\\_`".contains($0) }.count
        return marks * 12 > text.count
    }
}
