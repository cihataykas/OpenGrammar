import AppKit
import ApplicationServices
import OpenGrammarCore

/// Where the text of a rich text field is on the screen.
///
/// Chromium knows no positions for such a field as a whole, only for the pieces of text inside
/// it. That covers Chrome, but also Slack, Claude and most other apps made of web pages.
struct RichText {
    private struct Piece {
        var range: NSRange
        var element: AXElement
    }

    private var pieces: [Piece] = []

    /// `nil` if the field answers for its text itself.
    init?(_ field: AXElement, text: String) {
        let source = text as NSString
        let letter = source.rangeOfCharacter(from: .alphanumerics)
        guard letter.length > 0, field.bounds(for: letter) == nil else { return nil }

        let clock = ContinuousClock()
        let limit = clock.now + .milliseconds(200)
        var end = 0
        func visit(_ element: AXElement, depth: Int) {
            guard depth < 40, clock.now < limit else { return }
            let (role, value, children) = element.contents
            guard role == kAXStaticTextRole else {
                for child in children { visit(child, depth: depth + 1) }
                return
            }
            guard let value, !value.isEmpty else { return }
            // Bullets and the like are drawn, but not part of the text.
            let length = (value as NSString).length
            let area = NSRange(location: end, length: min(source.length - end, length + 300))
            let found = source.range(of: value, options: .literal, range: area)
            guard found.length > 0 else { return }
            pieces.append(Piece(range: found, element: element))
            end = NSMaxRange(found)
        }
        for child in field.contents.children { visit(child, depth: 0) }
        guard !pieces.isEmpty else { return nil }
    }

    /// The frame of a word. Parts of it can have a style of their own.
    func bounds(for range: NSRange) -> CGRect? {
        var result: CGRect?
        for piece in pieces {
            let shared = NSIntersectionRange(piece.range, range)
            guard shared.length > 0 else { continue }
            let local = NSRange(
                location: shared.location - piece.range.location, length: shared.length)
            guard let rect = piece.element.bounds(for: local) else { continue }
            result = result?.union(rect) ?? rect
        }
        return result
    }
}

extension UncountedBreaks {
    init(_ field: AXElement, text: String) {
        self.init()
        let length = (text as NSString).length
        func start(_ missing: Int) -> String? {
            field.string(for: NSRange(location: 0, length: length - missing))
        }
        let most = text.count(where: \.isNewline)
        guard most > 0, start(0) == nil, start(most) != nil else { return }
        // A range that is too long gets no answer. Look for the longest that does.
        var tooFew = 0
        var enough = most
        while enough - tooFew > 1 {
            let middle = (enough + tooFew) / 2
            if start(middle) == nil { tooFew = middle } else { enough = middle }
        }
        if let counted = start(enough) { self.init(text: text, counted: counted) }
    }
}
