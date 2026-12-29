public typealias ScreenID = UInt32

public struct Screen: Equatable, Sendable {
    public var id: ScreenID
    /// The part that windows may use, without the menu bar and the Dock.
    public var area: Rect

    public init(id: ScreenID, area: Rect) {
        self.id = id
        self.area = area
    }
}

/// Decides where every tiled window goes, with one tree per screen.
public struct Layout: Sendable {
    public var gap: Double
    public var padding: Double
    private(set) var trees: [ScreenID: LayoutTree] = [:]

    public init(gap: Double = 4, padding: Double = 4) {
        self.gap = gap
        self.padding = padding
    }

    /// Takes over the windows that are there now, from front to back, and gives the place of each one.
    /// Windows that are gone leave their space to others, and new ones get a place.
    public mutating func update(screens: [Screen], windows: [ListedWindow]) -> [WindowID: Rect] {
        guard let mainScreen = screens.first else { return [:] }
        let present = Set(windows.map(\.id))
        trees = trees.filter { id, _ in screens.contains { $0.id == id } }
        for (id, tree) in trees {
            for window in tree.windows where !present.contains(window) { trees[id]!.remove(window) }
        }

        let placed = Set(trees.values.flatMap(\.windows))
        // Windows that arrive together keep their order on screen.
        let new = windows.filter { !placed.contains($0.id) }.sorted { ($0.frame.x, $0.frame.y, $0.id) < ($1.frame.x, $1.frame.y, $1.id) }
        for window in new {
            let screen = screens.first { $0.area.contains(window.frame.center) } ?? mainScreen
            var tree = trees[screen.id] ?? LayoutTree()
            // The frontmost of the windows that were there already is the one that had focus.
            let neighbor = windows.first { placed.contains($0.id) && tree.windows.contains($0.id) }
            tree.insert(window.id, beside: neighbor?.id, in: screen.area.inset(by: padding), gap: gap)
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
