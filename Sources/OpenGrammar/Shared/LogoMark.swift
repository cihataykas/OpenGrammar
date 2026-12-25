import SwiftUI

/// The app's mark: "og", with the tail of the g as the line under a mistake.
/// The same drawing as Resources/AppIcon.icon, simplified for small sizes.
struct LogoMark: View {
    /// Width divided by height.
    static let aspectRatio: CGFloat = 1.1

    var body: some View {
        GeometryReader { geometry in
            LogoShape().stroke(
                style: StrokeStyle(
                    lineWidth: LogoShape.lineWidth * geometry.size.width, lineCap: .round,
                    lineJoin: .round))
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
    }
}

nonisolated struct LogoShape: Shape {
    /// As a part of the width.
    static let lineWidth: CGFloat = 0.1

    func path(in rect: CGRect) -> Path {
        // Drawn on a field of 100 by 91.
        let scale = rect.width / 100
        let point = { (x: CGFloat, y: CGFloat) in
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        var path = Path()
        for center in [25.0, 72.0] {
            path.addEllipse(
                in: CGRect(
                    origin: point(center - 20, 5), size: CGSize(width: 40 * scale, height: 40 * scale)))
        }
        path.move(to: point(94, 5))
        path.addLine(to: point(94, 68))
        path.addCurve(to: point(82, 85), control1: point(94, 78), control2: point(91, 85))
        path.addCurve(to: point(56, 70), control1: point(69, 85), control2: point(69, 70))
        path.addCurve(to: point(31, 85), control1: point(43, 70), control2: point(43, 85))
        path.addCurve(to: point(6, 70), control1: point(18, 85), control2: point(18, 70))
        return path
    }
}

extension LogoMark {
    /// For the menu bar. Drawn anew for every display, so it is sharp on all of them.
    static func menuBarImage(width: CGFloat) -> NSImage {
        let size = NSSize(width: width + 2, height: (width / aspectRatio).rounded(.up) + 2)
        let image = NSImage(size: size, flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(LogoShape().path(in: bounds.insetBy(dx: 1, dy: 1)).cgPath)
            context.setLineWidth(LogoShape.lineWidth * width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
