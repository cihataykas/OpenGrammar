import Foundation

/// Decides which corrections are worth an underline while the user is still typing.
public enum LiveFilter {
    /// - Parameters:
    ///   - changes: corrections with ranges inside `sentence`.
    ///   - isCasual: in chats, a missing capital or full stop is style, not a mistake.
    public static func relevant(
        _ changes: [TextChange], in sentence: String, isCasual: Bool
    ) -> [TextChange] {
        let end = (sentence as NSString).length
        return changes.filter { change in
            // Whoever is writing knows that the sentence is not finished yet.
            if NSMaxRange(change.range) == end, change.replacement == change.original + "." {
                return false
            }
            if isCasual, change.kind == .punctuation {
                let addsStop = stripped(change.replacement) == stripped(change.original)
                let onlyCase = change.replacement.lowercased(with: turkish)
                    == change.original.lowercased(with: turkish)
                if onlyCase, change.range.location == 0 { return false }
                if addsStop, NSMaxRange(change.range) == end, !change.replacement.hasSuffix("?") {
                    return false
                }
            }
            return true
        }
    }

    /// Corrections of a sentence moved to where the sentence is in the full text.
    public static func shifted(_ changes: [TextChange], by offset: Int) -> [TextChange] {
        changes.map { change in
            var moved = change
            moved.range.location += offset
            return moved
        }
    }

    /// Earlier corrections that still fit after an edit somewhere else in the text.
    public static func surviving(_ changes: [TextChange], in text: String) -> [TextChange] {
        let source = text as NSString
        return changes.filter {
            NSMaxRange($0.range) <= source.length && source.substring(with: $0.range) == $0.original
        }
    }

    private static let turkish = Locale(identifier: "tr")

    private static func stripped(_ text: String) -> String {
        text.lowercased(with: turkish).trimmingCharacters(in: CharacterSet(charactersIn: ".!…,"))
    }
}
