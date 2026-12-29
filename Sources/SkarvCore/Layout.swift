public typealias ScreenID = UInt32

public struct Screen: Equatable, Sendable {
    public var id: ScreenID
    public var frame: Rect
    /// The part that windows may use, without the menu bar and the Dock.
    public var area: Rect

    public init(id: ScreenID, frame: Rect, area: Rect) {
        self.id = id
        self.frame = frame
        self.area = area
    }
}

/// Decides where every tiled window goes, with one tree per screen.
public struct Layout: Sendable {
    public var gap: Double
    public var padding: Double
    private(set) var trees: [ScreenID: LayoutTree] = [:]
    /// The windows of the last update.
    private var last: [ListedWindow] = []

    public init(gap: Double = 4, padding: Double = 4) {
        self.gap = gap
        self.padding = padding
    }

    /// Takes over the windows that are there now, from front to back, and gives the place of each one.
    /// Windows that are gone leave their space to others, and new ones get a place.
    public mutating func update(screens: [Screen], windows: [ListedWindow]) -> [WindowID: Rect] {
        guard !screens.isEmpty else { return [:] }
        let present = Set(windows.map(\.id))
        trees = trees.filter { id, _ in screens.contains { $0.id == id } }
        // Another tab of the same window has its own number, but it is where the one before was.
        for old in last where !present.contains(old.id) {
            let arrived = windows.first { window in
                window.isAnotherTab(of: old) && !trees.values.contains { $0.windows.contains(window.id) }
            }
            guard let arrived else { continue }
            for id in trees.keys { trees[id]!.replace(old.id, with: arrived.id) }
        }
        last = windows
        for (id, tree) in trees {
            for window in tree.windows where !present.contains(window) { trees[id]!.remove(window) }
        }

        let placed = Set(trees.values.flatMap(\.windows))
        // Windows that arrive together keep their order on screen.
        let new = windows.filter { !placed.contains($0.id) }.sorted { ($0.frame.x, $0.frame.y, $0.id) < ($1.frame.x, $1.frame.y, $1.id) }
        let newByScreen = Dictionary(grouping: new) { window in
            let center = window.frame.center
            return screens.min { $0.frame.distance(to: center) < $1.frame.distance(to: center) }!.id
        }
        for screen in screens {
            guard let arrived = newByScreen[screen.id]?.map(\.id) else { continue }
            let area = screen.area.inset(by: padding)
            var tree = trees[screen.id] ?? LayoutTree()
            // The frontmost of the windows that were there already is the one that had focus.
            if var neighbor = windows.first(where: { tree.windows.contains($0.id) })?.id {
                for id in arrived {
                    tree.insert(id, beside: neighbor, in: area, gap: gap)
                    neighbor = id
                }
            } else {
                tree = LayoutTree(arrived, in: area, gap: gap)
            }
            trees[screen.id] = tree
        }

        var frames: [WindowID: Rect] = [:]
        for screen in screens {
            guard let tree = trees[screen.id] else { continue }
            frames.merge(tree.frames(in: screen.area.inset(by: padding), gap: gap)) { first, _ in first }
        }
        return frames
    }
}
