import Foundation

/// Recognizes a modifier key pressed and released twice in a row, with nothing in between.
public struct DoubleTapDetector: Sendable {
    /// Longest time a key may be held to count as a tap.
    public var maxHold: TimeInterval = 0.28
    /// Longest time between the first release and the second press.
    public var maxGap: TimeInterval = 0.32

    private var pressedAt: TimeInterval?
    private var firstTapEndedAt: TimeInterval?

    public init() {}

    /// - Returns: `true` when this event completes a double tap.
    public mutating func modifierChanged(isDown: Bool, othersDown: Bool, at time: TimeInterval) -> Bool {
        if othersDown {
            reset()
            return false
        }
        if isDown {
            if let ended = firstTapEndedAt, time - ended > maxGap { firstTapEndedAt = nil }
            pressedAt = time
            return false
        }
        guard let pressed = pressedAt, time - pressed <= maxHold else {
            reset()
            return false
        }
        pressedAt = nil
        if firstTapEndedAt != nil {
            reset()
            return true
        }
        firstTapEndedAt = time
        return false
    }

    /// Any other key or a click: the modifier was part of something else.
    public mutating func otherInput() { reset() }

    private mutating func reset() {
        pressedAt = nil
        firstTapEndedAt = nil
    }
}
