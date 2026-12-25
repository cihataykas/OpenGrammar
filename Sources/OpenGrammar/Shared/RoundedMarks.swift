import SwiftUI

/// Marks a piece of text that gets a rounded fill behind it. A background color in an
/// `AttributedString` can only draw sharp rectangles.
nonisolated struct RoundedMark: TextAttribute {}

extension View {
    /// Draws the fill behind every piece that carries a `RoundedMark`.
    func roundedMarks(_ color: Color) -> some View {
        backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { proxy in
                Path { path in
                    for anchored in layouts {
                        let origin = proxy[anchored.origin]
                        for line in anchored.layout {
                            for rect in Self.marked(in: line) {
                                path.addPath(
                                    Path(
                                        roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y),
                                        cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                .fill(color)
            }
        }
    }

    /// Runs that touch are one mark: a word can consist of several.
    private static func marked(in line: Text.Layout.Line) -> [CGRect] {
        var rects: [CGRect] = []
        for run in line where run[RoundedMark.self] != nil {
            let rect = run.typographicBounds.rect
            if let last = rects.last, abs(last.maxX - rect.minX) < 0.5 {
                rects[rects.count - 1] = last.union(rect)
            } else {
                rects.append(rect)
            }
        }
        // The gap between two words stays visible.
        return rects.map { $0.insetBy(dx: -4, dy: -1.5) }
    }
}
