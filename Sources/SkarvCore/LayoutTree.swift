/// The places of the tiled windows on one screen. Every split divides an area in two, and every window
/// fills what is left at the end of the splits (binary space partitioning).
public struct LayoutTree: Equatable, Sendable {
    indirect enum Node: Equatable, Sendable {
        case window(WindowID)
        case split(SplitDirection, ratio: Double, first: Node, second: Node)
    }

    var root: Node?

    public init() {}

    /// Gives windows that arrive together about equally large places, in the same order.
    public init(_ windows: [WindowID], in area: Rect, gap: Double) {
        root = Node(windows[...], in: area, gap: gap)
    }

    /// From left to right and top to bottom, as far as the splits go.
    public var windows: [WindowID] {
        root?.windows ?? []
    }

    public func frames(in area: Rect, gap: Double) -> [WindowID: Rect] {
        var frames: [WindowID: Rect] = [:]
        root?.visit(in: area, gap: gap) { frames[$0] = $1 }
        return frames
    }

    /// Adds a window by giving it the second half of another window's place. Without that window it shares
    /// the largest place. A wide place is split side by side, and a tall one top and bottom.
    public mutating func insert(_ window: WindowID, beside neighbor: WindowID?, in area: Rect, gap: Double) {
        guard let root else {
            self.root = .window(window)
            return
        }
        let frames = frames(in: area, gap: gap)
        guard frames[window] == nil else { return }
        // `windows` has a fixed order, so equally large places always give the same choice.
        let largest = windows.reversed().max { frames[$0]!.surface < frames[$1]!.surface }!
        let target = neighbor.flatMap { frames[$0] == nil ? nil : $0 } ?? largest
        let direction = SplitDirection(for: frames[target]!)
        self.root = root.replacing(target) {
            .split(direction, ratio: 0.5, first: .window(target), second: .window(window))
        }
    }

    /// Takes a window out of its place and puts it beside the target, by splitting the target's place. It
    /// arrives on the side that matches the direction, or keeps to the half that is nearest to where it was.
    public mutating func warp(_ window: WindowID, _ direction: Direction, to target: WindowID, in area: Rect, gap: Double) {
        guard window != target, let old = frames(in: area, gap: gap)[window], windows.contains(target) else { return }
        remove(window)
        let place = frames(in: area, gap: gap)[target]!
        let split = SplitDirection(for: place)
        let isFirst =
            if split == direction.split {
                direction.isBackward
            } else if split == .sideBySide {
                old.center.x < place.center.x
            } else {
                old.center.y < place.center.y
            }
        root = root!.replacing(target) {
            .split(split, ratio: 0.5, first: .window(isFirst ? window : target), second: .window(isFirst ? target : window))
        }
    }

    /// Gives the place of one window to another.
    public mutating func replace(_ window: WindowID, with new: WindowID) {
        root = root?.replacing(window) { .window(new) }
    }

    /// Takes a window out. The other side of its split gets the space.
    public mutating func remove(_ window: WindowID) {
        root = root?.removing(window)
    }
}

extension LayoutTree.Node {
    init?(_ windows: ArraySlice<WindowID>, in area: Rect, gap: Double) {
        guard let window = windows.first else { return nil }
        guard windows.count > 1 else {
            self = .window(window)
            return
        }
        let direction = SplitDirection(for: area)
        let parts = area.split(direction, gap: gap)
        let half = windows.count / 2
        self = .split(
            direction, ratio: 0.5, first: Self(windows.prefix(half), in: parts.first, gap: gap)!,
            second: Self(windows.dropFirst(half), in: parts.second, gap: gap)!)
    }

    var windows: [WindowID] {
        switch self {
        case .window(let id): [id]
        case .split(_, _, let first, let second): first.windows + second.windows
        }
    }

    func visit(in area: Rect, gap: Double, _ body: (WindowID, Rect) -> Void) {
        switch self {
        case .window(let id):
            body(id, area)
        case .split(let direction, let ratio, let first, let second):
            let parts = area.split(direction, ratio: ratio, gap: gap)
            first.visit(in: parts.first, gap: gap, body)
            second.visit(in: parts.second, gap: gap, body)
        }
    }

    func replacing(_ window: WindowID, with new: () -> Self) -> Self {
        switch self {
        case .window(let id):
            id == window ? new() : self
        case .split(let direction, let ratio, let first, let second):
            .split(
                direction, ratio: ratio, first: first.replacing(window, with: new),
                second: second.replacing(window, with: new))
        }
    }

    func removing(_ window: WindowID) -> Self? {
        switch self {
        case .window(let id):
            return id == window ? nil : self
        case .split(let direction, let ratio, let first, let second):
            guard let first = first.removing(window) else { return second }
            guard let second = second.removing(window) else { return first }
            return .split(direction, ratio: ratio, first: first, second: second)
        }
    }
}
