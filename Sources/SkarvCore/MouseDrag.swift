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

/// What a drag does with the window.
public enum MouseAction: Sendable {
    case move, resize

    /// Nil if the click is for the app. Shift is for trackpads, where dragging with the right button is hard.
    public init?(_ button: MouseButton, fn: Bool, shift: Bool, others: Bool) {
        guard fn, !others else { return nil }
        self = button == .right || shift ? .resize : .move
    }
}

/// Decides which mouse events skarv takes. The app under the pointer gets all others, unchanged.
public struct MouseFilter: Sendable {
    public enum Event: Equatable, Sendable {
        case began(WindowID, MouseAction, Point)
        case moved(Point)
        case ended(Point)
        case cancelled
    }

    /// The button that moves or resizes a window now.
    private var active: MouseButton?
    /// The last point of that drag.
    private var last = Point(x: 0, y: 0)
    /// Buttons that were pressed without the app knowing. It must not see them come up either.
    private var taken: Set<MouseButton> = []

    public init() {}

    /// `action` is nil if the click is for the app. `window` is only called if it isn't. It gives the window under the pointer, if skarv may move it.
    public mutating func pressed(
        _ button: MouseButton, at point: Point, action: MouseAction?, window: () -> WindowID?
    ) -> (isTaken: Bool, event: Event?) {
        // It can't go down twice, so macOS sent its release elsewhere, for example to another user's session.
        if active == button {
            let end = last
            self = MouseFilter()
            return (false, .ended(end))
        }
        // The other button does nothing during a drag, also when fn was released.
        if active != nil {
            taken.insert(button)
            return (true, nil)
        }
        // If it went down before, its release went elsewhere too. The app now sees this press, so it must see the release.
        taken.remove(button)
        guard let action, let window = window() else { return (false, nil) }
        active = button
        last = point
        taken.insert(button)
        return (true, .began(window, action, point))
    }

    /// The drag goes on when fn is released before the button.
    public mutating func dragged(_ button: MouseButton, to point: Point) -> (isTaken: Bool, event: Event?) {
        guard active == button else { return (taken.contains(button), nil) }
        last = point
        return (true, .moved(point))
    }

    public mutating func released(_ button: MouseButton, at point: Point) -> (isTaken: Bool, event: Event?) {
        let isTaken = taken.remove(button) != nil
        guard active == button else { return (isTaken, nil) }
        active = nil
        return (isTaken, .ended(point))
    }

    /// Escape ends the drag, but the app must still not see the button come up. Gives false if there is no drag, and the
    /// key is for the app.
    public mutating func cancel() -> Bool {
        defer { active = nil }
        return active != nil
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
