import AppKit

/// Where a panel goes: below its text, above it if there is no room, and always on the screen.
struct Placement {
    /// The text the panel belongs to, or the mouse, in AppKit coordinates.
    private(set) var anchor: CGRect
    private var size: CGSize = .zero
    private var isAbove = false

    init(anchor: CGRect) { self.anchor = anchor }

    init(nextTo text: CGRect?) {
        let mouse = CGRect(origin: NSEvent.mouseLocation, size: .zero).insetBy(dx: -4, dy: -4)
        self.init(anchor: text ?? mouse)
        // A selection taller than most of the screen leaves no room beside it.
        if let area = screen?.visibleFrame, anchor.height > area.height * 0.6 { anchor = mouse }
    }

    private var screen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
            ?? NSScreen.main
    }

    /// Takes a new size, and with the first one chooses the side.
    ///
    /// - Parameter room: the height the panel may still grow to.
    /// - Returns: whether the panel has to move.
    mutating func resize(to new: CGSize, room: CGFloat) -> Bool {
        guard new != size, new.height > 0 else { return false }
        if size == .zero, let area = screen?.visibleFrame {
            let needed = max(new.height, room)
            isAbove = anchor.minY - needed < area.minY && anchor.maxY + needed <= area.maxY
        }
        size = new
        return true
    }

    func frame(for size: CGSize) -> CGRect {
        guard let area = screen?.visibleFrame else { return CGRect(origin: anchor.origin, size: size) }
        let margin = Style.shadowMargin
        let gap: CGFloat = 8
        var origin = CGPoint(x: anchor.minX - margin, y: 0)
        origin.y =
            isAbove
            ? anchor.maxY + gap - margin
            : anchor.minY - gap - size.height + margin
        origin.x = min(max(origin.x, area.minX - margin + 8), area.maxX - size.width + margin - 8)
        origin.y = min(max(origin.y, area.minY - margin + 8), area.maxY - size.height + margin - 8)
        return CGRect(origin: origin, size: size)
    }
}
