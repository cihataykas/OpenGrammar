import SwiftUI

/// The few values the panels share.
///
/// The glass, the buttons and the selection are the ones macOS brings. Nothing is painted over
/// the glass, so it follows the system: light and dark, tinted or clear, reduced transparency.
enum Style {
    static let panelRadius: CGFloat = 28
    static let cardRadius: CGFloat = 26
    /// Space around glass inside its window, so that its shadow is not cut off.
    static let shadowMargin: CGFloat = 36
    /// Behind corrected words.
    static let mark = Color.green.opacity(0.3)
}

struct KeyHint: View {
    var key: String

    var body: some View {
        Text(verbatim: key).font(.system(size: 11, weight: .medium, design: .rounded))
    }
}
