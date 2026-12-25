import Foundation

/// Cuts long texts at line breaks so each part fits comfortably in one request.
public enum TextChunker {
    /// The parts joined together are always exactly the original text.
    public static func chunks(_ text: String, limit: Int = 2400) -> [String] {
        guard text.count > limit else { return text.isEmpty ? [] : [text] }
        var chunks: [String] = []
        var current = ""
        for piece in pieces(text, limit: limit) {
            if !current.isEmpty, current.count + piece.count > limit {
                chunks.append(current)
                current = ""
            }
            current += piece
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Lines with their line breaks; a line over the limit is cut into sentences, and a
    /// sentence over the limit at a space.
    private static func pieces(_ text: String, limit: Int) -> [String] {
        split(text) { $0.isNewline }.flatMap { line -> [String] in
            guard line.count > limit else { return [line] }
            return split(line) { ".!?…".contains($0) }.flatMap { sentence -> [String] in
                guard sentence.count > limit else { return [sentence] }
                var rest = Substring(sentence)
                var parts: [String] = []
                while rest.count > limit {
                    let window = rest.prefix(limit)
                    let cut = window.lastIndex(where: \.isWhitespace).map { rest.index(after: $0) }
                        ?? window.endIndex
                    parts.append(String(rest[..<cut]))
                    rest = rest[cut...]
                }
                return parts + (rest.isEmpty ? [] : [String(rest)])
            }
        }
    }

    private static func split(_ text: String, after isEnd: (Character) -> Bool) -> [String] {
        var parts: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if isEnd(character) {
                parts.append(current)
                current = ""
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }
}
