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

    /// A wide area is split side by side, and a tall one top and bottom.
    init(for area: Rect) {
        self = area.width >= area.height ? .sideBySide : .topAndBottom
    }
}

extension Rect {
    public var surface: Double { width * height }

    public var center: (x: Double, y: Double) { (x + width / 2, y + height / 2) }

    /// Zero for a point inside.
    public func distance(to point: (x: Double, y: Double)) -> Double {
        let horizontal = max(x - point.x, 0, point.x - (x + width))
        let vertical = max(y - point.y, 0, point.y - (y + height))
        return (horizontal * horizontal + vertical * vertical).squareRoot()
    }

    /// Apps round sizes, so frames that differ by less than a point count as the same.
    public func isClose(to other: Rect) -> Bool {
        abs(x - other.x) < 1 && abs(y - other.y) < 1 && abs(width - other.width) < 1 && abs(height - other.height) < 1
    }

    /// The area inside an equally wide edge on all sides. It is empty if the edges don't fit.
    public func inset(by padding: Double) -> Rect {
        let horizontal = min(padding, width / 2)
        let vertical = min(padding, height / 2)
        return Rect(x: x + horizontal, y: y + vertical, width: width - 2 * horizontal, height: height - 2 * vertical)
    }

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
