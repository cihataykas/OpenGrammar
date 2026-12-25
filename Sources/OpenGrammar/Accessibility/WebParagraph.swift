import ApplicationServices

/// The whole paragraph a piece of text on a web page is from. Chromium makes a new piece
/// for every bold word and link, so a sentence can be spread over many of them.
struct WebParagraph {
    private(set) var text = ""
    /// Where the piece begins in the paragraph.
    private(set) var offset: Int?

    /// Pages can have thousands of pieces next to each other.
    private static let limit = 80

    init?(around piece: AXElement, text value: String) {
        guard piece.role == kAXStaticTextRole, var parent = piece.parent else { return nil }
        while Self.isInline(parent), let next = parent.parent { parent = next }
        guard parent.raw("AXDOMClassList") != nil else { return nil }
        var count = 0
        add(parent, piece: piece, count: &count)
        let source = text as NSString
        guard let offset, offset + value.utf16.count <= source.length else { return nil }
    }

    private mutating func add(_ parent: AXElement, piece: AXElement, count: inout Int) {
        var previous: AXElement?
        for child in parent.children {
            count += 1
            guard count <= Self.limit else { return }
            if let previous, Self.isNewLine(child, after: previous, text: text) { text += "\n" }
            previous = child
            if child == piece { offset = text.utf16.count }
            if child.role == kAXStaticTextRole {
                text += child.value ?? ""
            } else if Self.isInline(child) {
                add(child, piece: piece, count: &count)
            } else {
                text += "\n"
            }
        }
    }

    /// A line break in the page is not part of the text. Two pieces without a space
    /// between them are one word, unless the second is further down.
    private static func isNewLine(
        _ element: AXElement, after previous: AXElement, text: String
    ) -> Bool {
        guard text.last?.isWhitespace == false, element.value?.first?.isWhitespace != true,
            let above = previous.frame, let below = element.frame
        else { return false }
        return below.minY >= above.maxY - 3
    }

    private static func isInline(_ element: AXElement) -> Bool {
        element.role == "AXLink" || element.subrole?.hasSuffix("StyleGroup") == true
    }
}
