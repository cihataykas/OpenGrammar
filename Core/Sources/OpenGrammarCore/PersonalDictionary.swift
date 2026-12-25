import Foundation

/// Words the user has said are right: names, brands, terms of their trade.
public struct PersonalDictionary: Codable, Hashable, Sendable {
    public private(set) var terms: [String]

    public init(terms: [String] = []) {
        self.terms = []
        for term in terms { add(term) }
    }

    public mutating func add(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !terms.contains(trimmed) else { return }
        terms.append(trimmed)
        terms.sort { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public mutating func remove(_ term: String) {
        terms.removeAll { $0 == term }
    }

    /// The terms that occur in a text, also with a suffix: "OpenGrammar'da", "Postiz'i".
    public func terms(in text: String) -> [String] {
        terms.filter { term in
            var search = text.startIndex..<text.endIndex
            while let found = text.range(of: term, options: .caseInsensitive, range: search) {
                let startsWord =
                    found.lowerBound == text.startIndex
                    || !isWordCharacter(text[text.index(before: found.lowerBound)])
                if startsWord { return true }
                search = found.upperBound..<text.endIndex
            }
            return false
        }
    }

    /// A change is refused when it would take a protected word out of the text.
    /// Fixing the suffix after the word is still allowed.
    public func protects(_ change: TextChange) -> Bool {
        terms(in: change.original).contains { term in
            change.original.contains(term) && !change.replacement.contains(term)
        }
    }

    public func contains(_ word: String) -> Bool {
        terms.contains { $0.compare(word, options: .caseInsensitive) == .orderedSame }
            || terms(in: word).contains { word.hasPrefix($0) }
    }

    private func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}
