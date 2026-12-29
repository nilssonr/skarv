public struct Size: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    func length(_ direction: SplitDirection) -> Double { direction == .sideBySide ? width : height }
}

/// How small windows may get when they are resized.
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
    /// last window in a row it is the edge before it. The edge stops where a window would get too small.
    mutating func resize(_ window: WindowID, _ direction: Direction, by points: Double, in area: Rect, limits: SizeLimits) {
        let change = direction.isBackward ? -points : points
        root = root?.movingEdge(of: window, direction.split, by: change, in: area, limits: limits) ?? root
    }

    /// Moves edges so that the window gets at least this size, as far as the other windows allow.
    mutating func grow(_ window: WindowID, to size: Size, in area: Rect, limits: SizeLimits) {
        for direction in [SplitDirection.sideBySide, .topAndBottom] {
            guard let place = frames(in: area, gap: limits.gap)[window] else { return }
            let missing = (size.length(direction) - place.length(direction)).rounded(.up)
            guard missing > 0, let isFirst = root?.isFirst(window, direction) else { continue }
            root = root?.movingEdge(of: window, direction, by: isFirst ? missing : -missing, in: area, limits: limits) ?? root
        }
    }

    /// Gives every window an equally large place, unless some need more.
    mutating func balance(in area: Rect, limits: SizeLimits) {
        root = root?.balanced(in: area, limits: limits)
    }
}

extension LayoutTree.Node {
    /// Gives nil if no split in this direction has the window.
    fileprivate func movingEdge(
        of window: WindowID, _ direction: SplitDirection, by change: Double, in area: Rect, limits: SizeLimits
    ) -> Self? {
        guard case .split(let own, let ratio, let first, let second) = self else { return nil }
        let isFirst = first.windows.contains(window)
        guard isFirst || second.windows.contains(window) else { return nil }
        let parts = area.split(own, ratio: ratio, gap: limits.gap)
        let inner = (isFirst ? first : second)
            .movingEdge(of: window, direction, by: change, in: isFirst ? parts.first : parts.second, limits: limits)
        if let inner { return .split(own, ratio: ratio, first: isFirst ? inner : first, second: isFirst ? second : inner) }

        guard own == direction else { return nil }
        let length = parts.first.length(own)
        let available = length + parts.second.length(own)
        guard available > 0 else { return self }
        // A side that is too small already doesn't get smaller, but it can grow.
        let lowest = min(first.smallest(own, limits: limits), length)
        let highest = max(available - second.smallest(own, limits: limits), length)
        let new = min(max(length + change, lowest), highest)
        return new == length ? self : .split(own, ratio: new / available, first: first, second: second)
    }

    /// Whether the window is on the first side of the closest split in this direction.
    fileprivate func isFirst(_ window: WindowID, _ direction: SplitDirection) -> Bool? {
        guard case .split(let own, _, let first, let second) = self else { return nil }
        let isFirst = first.windows.contains(window)
        guard isFirst || second.windows.contains(window) else { return nil }
        return (isFirst ? first : second).isFirst(window, direction) ?? (own == direction ? isFirst : nil)
    }

    /// The length that all windows in here need while the splits keep their ratios.
    private func smallest(_ direction: SplitDirection, limits: SizeLimits) -> Double {
        switch self {
        case .window(let id):
            return limits.minimum(of: id, direction)
        case .split(let own, let ratio, let first, let second):
            let lengths = (first.smallest(direction, limits: limits), second.smallest(direction, limits: limits))
            guard own == direction else { return max(lengths.0, lengths.1) }
            return max(lengths.0 / ratio, lengths.1 / (1 - ratio)).rounded(.up) + limits.gap
        }
    }

    /// The length that all windows in here need if the splits can move.
    private func smallestAfterBalancing(_ direction: SplitDirection, limits: SizeLimits) -> Double {
        switch self {
        case .window(let id):
            return limits.minimum(of: id, direction)
        case .split(let own, _, let first, let second):
            let lengths = (
                first.smallestAfterBalancing(direction, limits: limits), second.smallestAfterBalancing(direction, limits: limits)
            )
            return own == direction ? lengths.0 + lengths.1 + limits.gap : max(lengths.0, lengths.1)
        }
    }

    fileprivate func balanced(in area: Rect, limits: SizeLimits) -> Self {
        guard case .split(let own, _, let first, let second) = self else { return self }
        let count = Double(first.windows.count)
        var ratio = count / (count + Double(second.windows.count))
        let available = area.length(own) - limits.gap
        let lowest = first.smallestAfterBalancing(own, limits: limits)
        let highest = available - second.smallestAfterBalancing(own, limits: limits)
        if lowest <= highest { ratio = min(max(ratio, lowest / available), highest / available) }
        let parts = area.split(own, ratio: ratio, gap: limits.gap)
        return .split(
            own, ratio: ratio, first: first.balanced(in: parts.first, limits: limits),
            second: second.balanced(in: parts.second, limits: limits))
    }
}

extension Rect {
    fileprivate func length(_ direction: SplitDirection) -> Double { direction == .sideBySide ? width : height }
}
