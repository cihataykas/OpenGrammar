import Foundation

/// One correction inside a text.
public struct TextChange: Hashable, Sendable {
    public enum Kind: Sendable { case spelling, grammar, punctuation }

    /// Where the replaced part sits in the original, in UTF-16 units as the
    /// accessibility and text systems count them.
    public var range: NSRange
    public var original: String
    public var replacement: String
    public var kind: Kind

    public init(range: NSRange, original: String, replacement: String, kind: Kind) {
        self.range = range
        self.original = original
        self.replacement = replacement
        self.kind = kind
    }
}

/// A stretch of text for showing a correction with its changes marked.
public enum DiffSegment: Hashable, Sendable {
    case same(String)
    case removed(String)
    case added(String)
}

public enum TextDiff {
    /// The word-level corrections that turn `original` into `corrected`.
    ///
    /// Every change covers at least one word or character of the original, so that it can
    /// be underlined and replaced: an inserted comma belongs to the word before it.
    public static func changes(from original: String, to corrected: String) -> [TextChange] {
        guard original != corrected else { return [] }
        let old = tokenize(original)
        let new = tokenize(corrected)
        return hunks(old, new).flatMap { split($0, old, new) }.map { hunk in
            let range = nsRange(hunk.old, in: old)
            let before = text(old[hunk.old])
            let after = text(new[hunk.new])
            return TextChange(
                range: range, original: before, replacement: after,
                kind: kind(from: before, to: after))
        }
    }

    /// The original and the correction interleaved, for display.
    public static func segments(_ original: String, applying changes: [TextChange]) -> [DiffSegment] {
        let source = original as NSString
        var segments: [DiffSegment] = []
        var position = 0
        for change in changes.sorted(by: { $0.range.location < $1.range.location })
        where change.range.location >= position && NSMaxRange(change.range) <= source.length {
            if change.range.location > position {
                segments.append(.same(source.substring(
                    with: NSRange(location: position, length: change.range.location - position))))
            }
            // Keep the letters both sides share out of the marks: only "." was added to "word.".
            if change.replacement.hasPrefix(change.original) {
                segments.append(.same(change.original))
                segments.append(.added(String(change.replacement.dropFirst(change.original.count))))
            } else {
                segments.append(.removed(change.original))
                if !change.replacement.isEmpty { segments.append(.added(change.replacement)) }
            }
            position = NSMaxRange(change.range)
        }
        if position < source.length { segments.append(.same(source.substring(from: position))) }
        return segments
    }

    public static func apply(_ changes: [TextChange], to original: String) -> String {
        let result = NSMutableString(string: original)
        for change in changes.sorted(by: { $0.range.location > $1.range.location })
        where NSMaxRange(change.range) <= result.length {
            result.replaceCharacters(in: change.range, with: change.replacement)
        }
        return result as String
    }

    // MARK: - Tokens

    struct Token: Equatable {
        enum Kind { case word, space, mark }
        var text: String
        var kind: Kind
        var location: Int
        var length: Int

        static func == (a: Token, b: Token) -> Bool { a.text == b.text }
    }

    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var location = 0
        var current = ""
        var currentKind: Token.Kind?

        func flush() {
            guard let kind = currentKind, !current.isEmpty else { return }
            let length = current.utf16.count
            tokens.append(Token(text: current, kind: kind, location: location, length: length))
            location += length
            current = ""
        }

        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            let kind: Token.Kind
            if character.isLetter || character.isNumber {
                kind = .word
            } else if character.isNewline {
                kind = .mark
            } else if character.isWhitespace {
                kind = .space
            } else if "'’".contains(character), currentKind == .word,
                index + 1 < characters.count, characters[index + 1].isLetter
            {
                // The apostrophe in "it's" and "Ankara'ya" is part of the word.
                kind = .word
            } else {
                kind = .mark
            }
            if kind != currentKind || kind == .mark { flush() }
            currentKind = kind
            current.append(character)
        }
        flush()
        return tokens
    }

    // MARK: - Hunks

    private struct Hunk {
        var old: Range<Int>
        var new: Range<Int>
    }

    private static func hunks(_ old: [Token], _ new: [Token]) -> [Hunk] {
        // Which tokens survive, from the shortest edit script.
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var hunks: [Hunk] = []
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            if i < old.count, j < new.count, !removed.contains(i), !inserted.contains(j) {
                i += 1
                j += 1
                continue
            }
            let startOld = i
            let startNew = j
            while true {
                if i < old.count, removed.contains(i) {
                    i += 1
                } else if j < new.count, inserted.contains(j) {
                    j += 1
                } else if i < old.count, j < new.count, old[i].kind == .space,
                    (i + 1 < old.count && removed.contains(i + 1))
                        || (j + 1 < new.count && inserted.contains(j + 1))
                {
                    // One unchanged space between two changed words does not separate them.
                    i += 1
                    j += 1
                } else {
                    break
                }
            }
            let hunk = anchor(trim(Hunk(old: startOld..<i, new: startNew..<j), old, new), old, new)
            // Two changes that hold on to the same word are one change.
            if let last = hunks.last, hunk.old.lowerBound < last.old.upperBound {
                hunks[hunks.count - 1] = Hunk(
                    old: min(last.old.lowerBound, hunk.old.lowerBound)
                        ..< max(last.old.upperBound, hunk.old.upperBound),
                    new: min(last.new.lowerBound, hunk.new.lowerBound)
                        ..< max(last.new.upperBound, hunk.new.upperBound))
            } else {
                hunks.append(hunk)
            }
        }
        return hunks
    }

    /// Leaves out a space that both sides begin or end with.
    private static func trim(_ hunk: Hunk, _ old: [Token], _ new: [Token]) -> Hunk {
        var result = hunk
        while result.old.count > 1, result.new.count > 1,
            old[result.old.upperBound - 1].kind == .space,
            old[result.old.upperBound - 1] == new[result.new.upperBound - 1]
        {
            result.old = result.old.dropLast()
            result.new = result.new.dropLast()
        }
        while result.old.count > 1, result.new.count > 1,
            old[result.old.lowerBound].kind == .space,
            old[result.old.lowerBound] == new[result.new.lowerBound]
        {
            result.old = result.old.dropFirst()
            result.new = result.new.dropFirst()
        }
        return result
    }

    /// Gives a pure insertion something of the original to hold on to.
    private static func anchor(_ hunk: Hunk, _ old: [Token], _ new: [Token]) -> Hunk {
        guard hunk.old.isEmpty || old[hunk.old].allSatisfy({ $0.kind == .space }) else { return hunk }
        var result = hunk
        if hunk.old.lowerBound > 0, old[hunk.old.lowerBound - 1].text != "\n" {
            result.old = (hunk.old.lowerBound - 1)..<hunk.old.upperBound
            result.new = (hunk.new.lowerBound - 1)..<hunk.new.upperBound
            // A space alone cannot be underlined either, so take the word before it too.
            if old[result.old.lowerBound].kind == .space, result.old.lowerBound > 0 {
                result.old = (result.old.lowerBound - 1)..<result.old.upperBound
                result.new = (result.new.lowerBound - 1)..<result.new.upperBound
            }
        } else if hunk.old.upperBound < old.count {
            result.old = hunk.old.lowerBound..<(hunk.old.upperBound + 1)
            result.new = hunk.new.lowerBound..<(hunk.new.upperBound + 1)
        }
        return result
    }

    /// Splits a run of changed words into one change per word when they line up.
    private static func split(_ hunk: Hunk, _ old: [Token], _ new: [Token]) -> [Hunk] {
        let oldGroups = groups(hunk.old, old)
        let newGroups = groups(hunk.new, new)
        let spaces = { (range: Range<Int>, tokens: [Token]) in
            tokens[range].filter { $0.kind == .space }.map(\.text)
        }
        guard oldGroups.count > 1, oldGroups.count == newGroups.count,
            old[hunk.old.lowerBound].kind != .space, new[hunk.new.lowerBound].kind != .space,
            spaces(hunk.old, old) == spaces(hunk.new, new)
        else {
            // White space at the ends would be lost between the pairs.
            guard oldGroups.first?.lowerBound == hunk.old.lowerBound,
                oldGroups.last?.upperBound == hunk.old.upperBound,
                newGroups.first?.lowerBound == hunk.new.lowerBound,
                newGroups.last?.upperBound == hunk.new.upperBound
            else { return [hunk] }
            return align(oldGroups, newGroups, old, new) ?? [hunk]
        }
        return zip(oldGroups, newGroups).compactMap { before, after in
            Array(old[before]) == Array(new[after]) ? nil : Hunk(old: before, new: after)
        }
    }

    /// Pairs words that belong together when some were split or joined:
    /// "yarin bende" → "yarın ben de" is one change for "yarin" and one for "bende".
    private static func align(
        _ a: [Range<Int>], _ b: [Range<Int>], _ old: [Token], _ new: [Token]
    ) -> [Hunk]? {
        guard a.count > 1 || b.count > 1, !a.isEmpty, !b.isEmpty, a.count <= 40, b.count <= 40 else {
            return nil
        }
        let letters = { (range: Range<Int>, tokens: [Token]) in
            tokens[range].filter { $0.kind == .word }.map(\.text).joined()
                .replacingOccurrences(of: "ı", with: "i")
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        }
        let before = a.map { Array(letters($0, old)) }
        let after = b.map { Array(letters($0, new)) }
        struct Step {
            var cost: Double
            var from: (Int, Int)
        }
        var best = Array(
            repeating: Array<Step?>(repeating: nil, count: b.count + 1), count: a.count + 1)
        best[0][0] = Step(cost: 0, from: (0, 0))
        for i in 0..<a.count {
            for j in 0..<b.count {
                guard let here = best[i][j] else { continue }
                for (di, dj) in [(1, 1), (1, 2), (2, 1)] where i + di <= a.count && j + dj <= b.count {
                    let left = before[i..<i + di].flatMap(\.self)
                    let right = after[j..<j + dj].flatMap(\.self)
                    let distance = editDistance(left, right)
                    // Words that hardly look alike do not belong together.
                    guard distance * 2 <= max(left.count, right.count) else { continue }
                    let cost = here.cost + Double(distance) + (di == dj ? 0 : 0.5)
                    if best[i + di][j + dj].map({ cost < $0.cost }) ?? true {
                        best[i + di][j + dj] = Step(cost: cost, from: (i, j))
                    }
                }
            }
        }
        guard best[a.count][b.count] != nil else { return nil }
        var pairs: [Hunk] = []
        var (i, j) = (a.count, b.count)
        while i > 0, let step = best[i][j] {
            let (pi, pj) = step.from
            pairs.insert(
                Hunk(
                    old: a[pi].lowerBound..<a[i - 1].upperBound,
                    new: b[pj].lowerBound..<b[j - 1].upperBound), at: 0)
            (i, j) = (pi, pj)
        }
        // What stands between the pairs has to be the same on both sides.
        for (first, second) in zip(pairs, pairs.dropFirst())
        where Array(old[first.old.upperBound..<second.old.lowerBound])
            != Array(new[first.new.upperBound..<second.new.lowerBound])
        {
            return nil
        }
        return pairs.filter { Array(old[$0.old]) != Array(new[$0.new]) }
    }

    /// Token ranges between white space.
    private static func groups(_ range: Range<Int>, _ tokens: [Token]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start: Int?
        for index in range {
            if tokens[index].kind == .space {
                if let begin = start { result.append(begin..<index) }
                start = nil
            } else if start == nil {
                start = index
            }
        }
        if let begin = start { result.append(begin..<range.upperBound) }
        return result
    }

    private static func nsRange(_ range: Range<Int>, in tokens: [Token]) -> NSRange {
        guard let first = tokens[range].first, let last = tokens[range].last else {
            return NSRange(location: tokens.last.map { $0.location + $0.length } ?? 0, length: 0)
        }
        return NSRange(
            location: first.location, length: last.location + last.length - first.location)
    }

    private static func text(_ tokens: ArraySlice<Token>) -> String {
        tokens.map(\.text).joined()
    }

    // MARK: - Kind

    static func kind(from original: String, to replacement: String) -> TextChange.Kind {
        func letters(_ text: String) -> String {
            text.lowercased(with: Locale(identifier: "tr")).filter { $0.isLetter || $0.isNumber }
        }
        let before = letters(original)
        let after = letters(replacement)
        if before == after {
            // Same letters: a split or joined word is spelling, the rest is punctuation or case.
            let wordCount = { (text: String) in text.split(whereSeparator: \.isWhitespace).count }
            return wordCount(original) == wordCount(replacement) ? .punctuation : .spelling
        }
        let sameWordCount =
            !original.contains(where: \.isWhitespace) && !replacement.contains(where: \.isWhitespace)
        let fold = { (text: String) in
            text.replacingOccurrences(of: "ı", with: "i")
                .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        }
        if fold(before) == fold(after) { return .spelling }
        let allowed = max(1, min(before.count, after.count) / 4)
        if sameWordCount, before.first == after.first,
            editDistance(Array(before), Array(after)) <= allowed,
            // A changed ending is usually grammar: "çalışmaları" → "çalışması", "go" → "goes".
            before.last == after.last
        {
            return .spelling
        }
        return .grammar
    }

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let next = min(row[j] + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = row[j]
                row[j] = next
            }
        }
        return row[b.count]
    }
}
