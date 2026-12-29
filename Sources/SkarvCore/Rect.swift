/// An area on screen in points, with the origin at the top left.
public struct Rect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum SplitDirection: Sendable {
    case sideBySide
    case topAndBottom
}

extension Rect {
    /// Divides the area in two with a gap between the parts. `ratio` is the first part's share
    /// of the space that is left after the gap.
    ///
    /// The first part is rounded to whole points and the second takes the rest, so the two parts
    /// and the gap always add up to the whole area. If the gap doesn't fit, both parts are empty.
    public func split(_ direction: SplitDirection, ratio: Double = 0.5, gap: Double) -> (first: Rect, second: Rect) {
        precondition((0...1).contains(ratio), "ratio must be between 0 and 1")
        precondition(gap >= 0, "gap can't be negative")

        let length = direction == .sideBySide ? width : height
        let gap = min(gap, length)
        let available = length - gap
        let firstLength = min((available * ratio).rounded(), available)

        var first = self
        var second = self
        switch direction {
        case .sideBySide:
            first.width = firstLength
            second.x += firstLength + gap
            second.width = available - firstLength
        case .topAndBottom:
            first.height = firstLength
            second.y += firstLength + gap
            second.height = available - firstLength
        }
        return (first, second)
    }
}
