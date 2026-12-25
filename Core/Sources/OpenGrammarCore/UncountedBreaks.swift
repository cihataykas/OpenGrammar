import Foundation

/// Chromium leaves the breaks between paragraphs out of the ranges of a text field, although
/// they are in its text. This converts between the two.
public struct UncountedBreaks: Sendable {
    private var places: [Int] = []

    public init() {}

    /// - Parameter counted: the same text without some of its breaks.
    public init(text: String, counted: String) {
        let source = Array(text.utf16)
        let other = Array(counted.utf16)
        var position = 0
        var found: [Int] = []
        for (index, unit) in source.enumerated() {
            if position < other.count, other[position] == unit {
                position += 1
            } else if unit == 10 {
                found.append(index)
            } else {
                // Not the same text after all.
                return
            }
        }
        places = found
    }

    /// The range that selects this part of the text in the field.
    public func fieldRange(for range: NSRange) -> NSRange {
        let before = places.count { $0 < range.location }
        let inside = places.count { $0 >= range.location && $0 < NSMaxRange(range) }
        return NSRange(location: range.location - before, length: range.length - inside)
    }

    /// Where the cursor of the field is in the text.
    public func textLocation(for location: Int) -> Int {
        var result = location
        for place in places where place < result { result += 1 }
        return result
    }
}
