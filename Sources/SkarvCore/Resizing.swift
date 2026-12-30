public struct Size: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    func length(_ direction: SplitDirection) -> Double { direction == .sideBySide ? width : height }

    /// The larger of both, for the width and the height.
    public func union(_ other: Size) -> Size {
        Size(width: max(width, other.width), height: max(height, other.height))
    }
}

/// How much space windows need.
struct SizeLimits {
    /// For every window, also if its app allows less.
    static let smallest = 100.0
    var gap: Double
    var minimums: [WindowID: Size] = [:]

    func minimum(of window: WindowID, _ direction: SplitDirection) -> Double {
        max(Self.smallest, minimums[window]?.length(direction).rounded(.up) ?? 0)
    }
}

extension LayoutTree {
    /// Moves an edge of the window. This is the edge it shares with the other side of the closest split, so for the
    /// last window in a row it is the edge before it. The edge stops where a window would get too small. `current` are the
    /// limits that gave the places on screen, if those were others.
    mutating func resize(
        _ window: WindowID, _ direction: Direction, by points: Double, in area: Rect, limits: SizeLimits, current: SizeLimits? = nil
    ) {
        let change = direction.isBackward ? -points : points
        root = root?.movingEdge(
            of: window, direction.split, by: change, in: area, limits: limits, current: current ?? limits) ?? root
    }

    /// Moves the edge on one side of the window to a position. Nothing happens at the edge of the screen, where no other
    /// window shares it.
    mutating func moveEdge(
        _ side: Direction, of window: WindowID, to position: Double, in area: Rect, limits: SizeLimits, current: SizeLimits
    ) {
        guard let place = frames(in: area, gap: current.gap, minimums: current.minimums)[window] else { return }
        root = root?.movingEdge(
            of: window, side.split, by: position - place.edge(side), in: area, limits: limits, current: current,
            isFirst: !side.isBackward) ?? root
    }

    /// Gives every window an equally large place. Windows that need more still get that.
    mutating func balance() {
        root = root?.balanced
    }
}

extension LayoutTree.Node {
    /// The length that the windows in here need, if all splits can move.
    func needed(_ direction: SplitDirection, limits: SizeLimits) -> Double {
        switch self {
        case .window(let id):
            return limits.minimum(of: id, direction)
        case .split(let own, _, let first, let second):
            let lengths = (first.needed(direction, limits: limits), second.needed(direction, limits: limits))
            return own == direction ? lengths.0 + lengths.1 + limits.gap : max(lengths.0, lengths.1)
        }
    }

    /// Divides the area of a split. The ratio is what the user chose, and it stays as it is. A side that needs more gets
    /// that for as long as it needs it. If both sides need more than there is, they share it in the same proportion.
    static func divide(
        _ area: Rect, _ direction: SplitDirection, ratio: Double, _ first: Self, _ second: Self, limits: SizeLimits
    ) -> (first: Rect, second: Rect) {
        let available = area.length(direction) - limits.gap
        guard available > 0 else { return area.split(direction, ratio: ratio, gap: limits.gap) }
        let needs = (first.needed(direction, limits: limits), second.needed(direction, limits: limits))
        let length =
            if needs.0 + needs.1 <= available {
                min(max((available * ratio).rounded(), needs.0), available - needs.1)
            } else {
                available * needs.0 / (needs.0 + needs.1)
            }
        return area.split(direction, ratio: length / available, gap: limits.gap)
    }

    /// Gives nil if no split in this direction has the window. With `isFirst`, only splits count that have it on that side.
    fileprivate func movingEdge(
        of window: WindowID, _ direction: SplitDirection, by change: Double, in area: Rect, limits: SizeLimits, current: SizeLimits,
        isFirst wanted: Bool? = nil
    ) -> Self? {
        guard case .split(let own, let ratio, let first, let second) = self else { return nil }
        let isFirst = first.windows.contains(window)
        guard isFirst || second.windows.contains(window) else { return nil }
        let parts = Self.divide(area, own, ratio: ratio, first, second, limits: current)
        let inner = (isFirst ? first : second)
            .movingEdge(
                of: window, direction, by: change, in: isFirst ? parts.first : parts.second, limits: limits, current: current,
                isFirst: wanted)
        if let inner { return .split(own, ratio: ratio, first: isFirst ? inner : first, second: isFirst ? second : inner) }

        guard own == direction, wanted == nil || wanted == isFirst else { return nil }
        let length = parts.first.length(own)
        let available = length + parts.second.length(own)
        let (lowest, highest) = (first.needed(own, limits: limits), available - second.needed(own, limits: limits))
        guard available > 0, lowest <= highest else { return self }
        let new = min(max(length + change, lowest), highest)
        return new == length ? self : .split(own, ratio: new / available, first: first, second: second)
    }

    fileprivate var balanced: Self {
        guard case .split(let own, _, let first, let second) = self else { return self }
        let count = Double(first.windows.count)
        return .split(
            own, ratio: count / (count + Double(second.windows.count)), first: first.balanced, second: second.balanced)
    }
}

extension Rect {
    func length(_ direction: SplitDirection) -> Double { direction == .sideBySide ? width : height }

    /// At least this size, but never past the edges of the area. It grows to the right and down first.
    func enlarged(to size: Size, in area: Rect) -> Rect {
        var frame = self
        frame.width = min(max(width, size.width), max(width, area.width))
        frame.height = min(max(height, size.height), max(height, area.height))
        frame.x = max(min(x, area.x + area.width - frame.width), min(x, area.x))
        frame.y = max(min(y, area.y + area.height - frame.height), min(y, area.y))
        return frame
    }
}
