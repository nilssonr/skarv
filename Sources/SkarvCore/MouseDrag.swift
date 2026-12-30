public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum MouseButton: Sendable {
    case left, right
}

/// Decides which mouse events skarv takes. The app under the pointer gets all others, unchanged.
public struct MouseFilter: Sendable {
    public enum Event: Equatable, Sendable {
        case began(WindowID, MouseButton, Point)
        case moved(Point)
        case ended(Point)
    }

    /// The button that moves or resizes a window now.
    private var active: MouseButton?
    /// Buttons that were pressed without the app knowing. It must not see them come up either.
    private var taken: Set<MouseButton> = []

    public init() {}

    /// `window` is only called if fn is held. It gives the window under the pointer, if skarv may move it.
    public mutating func pressed(
        _ button: MouseButton, at point: Point, withFn: Bool, window: () -> WindowID?
    ) -> (isTaken: Bool, event: Event?) {
        guard withFn else { return (false, nil) }
        // The other button does nothing during a drag.
        if active != nil {
            taken.insert(button)
            return (true, nil)
        }
        guard let window = window() else { return (false, nil) }
        active = button
        taken.insert(button)
        return (true, .began(window, button, point))
    }

    /// The drag goes on when fn is released before the button.
    public mutating func dragged(_ button: MouseButton, to point: Point) -> (isTaken: Bool, event: Event?) {
        (taken.contains(button), active == button ? .moved(point) : nil)
    }

    public mutating func released(_ button: MouseButton, at point: Point) -> (isTaken: Bool, event: Event?) {
        let isTaken = taken.remove(button) != nil
        guard active == button else { return (isTaken, nil) }
        active = nil
        return (isTaken, .ended(point))
    }

    /// macOS no longer sends events. Gives true if a drag was going on.
    public mutating func reset() -> Bool {
        defer { self = MouseFilter() }
        return active != nil
    }
}

/// The corner of a window that is nearest to a point.
public struct Corner: Equatable, Sendable {
    public var horizontal: Direction
    public var vertical: Direction

    public init(of frame: Rect, nearestTo point: Point) {
        horizontal = point.x < frame.center.x ? .west : .east
        vertical = point.y < frame.center.y ? .north : .south
    }
}

extension Rect {
    /// Moves one corner. The opposite one stays where it is, also when the smallest size is reached.
    public func moving(_ corner: Corner, by change: Point, minimum: Size) -> Rect {
        var frame = self
        let isWest = corner.horizontal == .west
        let isNorth = corner.vertical == .north
        frame.width = max(width + (isWest ? -change.x : change.x), minimum.width)
        frame.height = max(height + (isNorth ? -change.y : change.y), minimum.height)
        if isWest { frame.x = x + width - frame.width }
        if isNorth { frame.y = y + height - frame.height }
        return frame
    }

    /// The position of the edge on this side.
    public func edge(_ side: Direction) -> Double {
        switch side {
        case .west: x
        case .east: x + width
        case .north: y
        case .south: y + height
        }
    }
}
