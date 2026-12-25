import Foundation
import NaturalLanguage

public enum WordSplitter {
    /// The words of a text, without the spaces and marks between them.
    public static func words(in text: String) -> [TextSpan] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap { range in
            guard text[range].contains(where: \.isLetter) else { return nil }
            return TextSpan(range: NSRange(range, in: text), text: String(text[range]))
        }
    }

    /// The word at a UTF-16 position, or the one that ends there.
    public static func word(at position: Int, in text: String) -> TextSpan? {
        let source = text as NSString
        guard position >= 0, position <= source.length else { return nil }
        // Only this paragraph, as the text can be a whole book.
        let paragraph = source.paragraphRange(for: NSRange(location: position, length: 0))
        let local = position - paragraph.location
        let found = words(in: source.substring(with: paragraph)).last {
            $0.range.location <= local && local <= NSMaxRange($0.range)
        }
        guard var found else { return nil }
        found.range.location += paragraph.location
        return found
    }
}

extension SentenceSplitter {
    /// The sentence around a word.
    public static func sentence(around range: NSRange, in text: String) -> String? {
        let source = text as NSString
        guard range.location >= 0, NSMaxRange(range) <= source.length else { return nil }
        let paragraph = source.paragraphRange(for: range)
        let local = NSRange(location: range.location - paragraph.location, length: range.length)
        return sentences(in: source.substring(with: paragraph))
            .first { NSIntersectionRange($0.range, local).length > 0 }?.text
    }
}
