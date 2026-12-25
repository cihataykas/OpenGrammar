import Foundation

/// Turns lines read from the screen back into running text.
public enum LineJoiner {
    /// A line that was only broken to fit its column is joined with the next one.
    public static func join(_ lines: [String]) -> String {
        let lines = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let longest = lines.map(\.count).max() ?? 0
        var text = ""
        for (index, line) in lines.enumerated() {
            guard index > 0 else {
                text = line
                continue
            }
            let previous = lines[index - 1]
            if previous.hasSuffix("-"), previous.dropLast().last?.isLetter == true,
                line.first?.isLowercase == true
            {
                text.removeLast()
                text += line
                continue
            }
            let endsSentence = previous.last.map { ".!?:…".contains($0) } ?? false
            let isFull = previous.count * 10 >= longest * 6
            let startsItem = line.first.map { "•-–*".contains($0) } ?? false
            let continues = line.first?.isLowercase == true || (isFull && !endsSentence)
            text += (continues && !startsItem ? " " : "\n") + line
        }
        return text
    }
}
