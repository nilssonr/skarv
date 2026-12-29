public enum Direction: String, CaseIterable, Sendable {
    case west, south, north, east

    /// True for west and north, which come first in a split.
    var isBackward: Bool { self == .west || self == .north }

    var split: SplitDirection { self == .west || self == .east ? .sideBySide : .topAndBottom }

    /// The nearest window in this direction that is at least partly level with the given one. If several are
    /// equally near, the first in `recent` wins.
    public func neighbor(of window: WindowID, in frames: [WindowID: Rect], recent: [WindowID]) -> WindowID? {
        guard let from = frames[window] else { return nil }
        func rank(_ id: WindowID) -> Int { recent.firstIndex(of: id) ?? recent.count }
        return
            frames
            .filter { id, frame in id != window && isLevel(from, frame) && distance(from, frame) > -1 }
            .min { a, b in
                let (near, far) = (distance(from, a.value), distance(from, b.value))
                // Apps round sizes, so nearly the same distance counts as equal.
                if abs(near - far) >= 1 { return near < far }
                return (rank(a.key), a.key) < (rank(b.key), b.key)
            }?.key
    }

    private func distance(_ from: Rect, _ to: Rect) -> Double {
        switch self {
        case .west: from.x - (to.x + to.width)
        case .east: to.x - (from.x + from.width)
        case .north: from.y - (to.y + to.height)
        case .south: to.y - (from.y + from.height)
        }
    }

    private func isLevel(_ a: Rect, _ b: Rect) -> Bool {
        switch split {
        case .sideBySide: min(a.y + a.height, b.y + b.height) - max(a.y, b.y) >= 1
        case .topAndBottom: min(a.x + a.width, b.x + b.width) - max(a.x, b.x) >= 1
        }
    }
}
