import SwiftUI

/// Marks a word in its text while its card is open. Clicks go straight through.
final class WordHighlight {
    private let panel = FloatingPanel(takesKeyboard: false)

    init() {
        panel.ignoresMouseEvents = true
        panel.level = .floating
    }

    /// The marked part of the screen, while there is one.
    private(set) var area: CGRect?

    func show(over word: CGRect) {
        area = word
        panel.host(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .systemBlue).opacity(0.3)))
        panel.setFrame(word.insetBy(dx: -3, dy: -1), display: true)
        panel.fadeIn()
    }

    func hide() {
        area = nil
        panel.fadeOut()
    }
}
