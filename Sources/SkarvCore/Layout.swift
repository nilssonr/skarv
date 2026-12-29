public typealias ScreenID = UInt32
public typealias SpaceID = UInt64

public struct Screen: Equatable, Sendable {
    public var id: ScreenID
    public var frame: Rect
    /// The part that windows may use, without the menu bar and the Dock.
    public var area: Rect
    /// The desktop that is showing, or nil while a full screen app is.
    public var desktop: SpaceID?

    public init(id: ScreenID, frame: Rect, area: Rect, desktop: SpaceID?) {
        self.id = id
        self.frame = frame
        self.area = area
        self.desktop = desktop
    }
}

/// Decides where every tiled window goes. Every desktop has its own tree on every screen.
public struct Layout: Sendable {
    public var gap: Double
    public var padding: Double
    private(set) var trees: [Place: LayoutTree] = [:]
    /// The windows of the last update, and those on other desktops as they were when they last showed.
    private var last: [ListedWindow] = []
    /// Windows that fill their desktop for now. Their place in the tree stays.
    private var zoomed: Set<WindowID> = []
    /// The trees as they were just before a window left that still exists, for example to go full screen.
    private var before: [WindowID: (place: Place, tree: LayoutTree)] = [:]

    struct Place: Hashable {
        var screen: ScreenID
        var desktop: SpaceID
    }

    public init(gap: Double = 4, padding: Double = 4) {
        self.gap = gap
        self.padding = padding
    }

    /// All windows that have a place, also on desktops that aren't showing.
    public var windows: Set<WindowID> {
        Set(trees.values.flatMap(\.windows))
    }

    /// Also has windows that may come back to their old place.
    public var known: Set<WindowID> { windows.union(before.keys) }

    public func isZoomed(_ window: WindowID) -> Bool { zoomed.contains(window) }

    public mutating func toggleZoom(_ window: WindowID) {
        guard windows.contains(window) else { return }
        if zoomed.remove(window) == nil { zoomed.insert(window) }
    }

    /// The frames of the zoomed windows that are showing.
    public func zoomedFrames(screens: [Screen]) -> [WindowID: Rect] {
        var frames: [WindowID: Rect] = [:]
        for window in zoomed { frames[window] = showing(window, screens)?.area }
        return frames
    }

    /// Keeps the old places of windows that left, when another tab of a window is selected.
    public mutating func tabChanged(from old: WindowID, to new: WindowID) {
        if let own = before.removeValue(forKey: old) { before[new] = own }
        for window in before.keys { before[window]!.tree.replace(old, with: new) }
    }

    public func hasWindows(on desktop: SpaceID) -> Bool {
        trees.keys.contains { $0.desktop == desktop }
    }

    private func place(of screen: Screen) -> Place? {
        screen.desktop.map { Place(screen: screen.id, desktop: $0) }
    }

    /// Moves a window beside another one, and gives false if they aren't on the same desktop.
    public mutating func warp(_ window: WindowID, _ direction: Direction, to target: WindowID, screens: [Screen]) -> Bool {
        for screen in screens {
            guard let place = place(of: screen), let tree = trees[place], tree.windows.contains(window),
                tree.windows.contains(target)
            else { continue }
            trees[place]!.warp(window, direction, to: target, in: screen.area.inset(by: padding), gap: gap)
            return true
        }
        return false
    }

    /// Moves an edge of a window that is showing.
    public mutating func resize(
        _ window: WindowID, _ direction: Direction, by points: Double, minimums: [WindowID: Size], screens: [Screen]
    ) {
        guard let (place, area) = showing(window, screens) else { return }
        trees[place]!.resize(window, direction, by: points, in: area, limits: SizeLimits(gap: gap, minimums: minimums))
    }

    /// Makes room for a window that is larger than its place.
    public mutating func grow(_ window: WindowID, to size: Size, minimums: [WindowID: Size], screens: [Screen]) {
        guard let (place, area) = showing(window, screens) else { return }
        trees[place]!.grow(window, to: size, in: area, limits: SizeLimits(gap: gap, minimums: minimums))
    }

    private func showing(_ window: WindowID, _ screens: [Screen]) -> (Place, area: Rect)? {
        for screen in screens {
            if let place = place(of: screen), trees[place]?.windows.contains(window) == true {
                return (place, screen.area.inset(by: padding))
            }
        }
        return nil
    }

    /// Gives all windows on these desktops, as far as they are showing, equally large places.
    public mutating func balance(desktops: Set<SpaceID>, minimums: [WindowID: Size], screens: [Screen]) {
        for screen in screens {
            guard let place = place(of: screen), desktops.contains(place.desktop) else { continue }
            trees[place]?.balance(in: screen.area.inset(by: padding), limits: SizeLimits(gap: gap, minimums: minimums))
        }
    }

    /// Takes over the windows that are showing now, from front to back, and gives the place of each one.
    /// Windows that are gone leave their space to others, and new ones get a place.
    ///
    /// `spaces` has every window that exists, with the desktops it is on. That is none for a full screen
    /// window, which keeps its place until its desktop shows without it. Desktops that aren't showing keep
    /// their layout, except for windows that were closed or moved to another desktop.
    public mutating func update(
        screens: [Screen], windows: [ListedWindow], spaces: [WindowID: Set<SpaceID>]
    ) -> [WindowID: Rect] {
        guard !screens.isEmpty else { return [:] }
        let present = Set(windows.map(\.id))
        let showing = Set(screens.compactMap(place))
        trees = trees.filter { place, _ in screens.contains { $0.id == place.screen } }

        // Another tab of the same window has its own number, but it is where the one before was.
        for old in last where !present.contains(old.id) {
            let arrived = windows.first { window in
                window.isAnotherTab(of: old) && !trees.values.contains { $0.windows.contains(window.id) }
            }
            guard let arrived else { continue }
            for place in showing { trees[place]?.replace(old.id, with: arrived.id) }
            if zoomed.remove(old.id) != nil { zoomed.insert(arrived.id) }
            tabChanged(from: old.id, to: arrived.id)
        }

        before = before.filter { spaces[$0.key] != nil }
        for (place, tree) in trees {
            for window in tree.windows {
                let isOnDesktop = spaces[window].map { $0.isEmpty || $0.contains(place.desktop) } ?? false
                if !isOnDesktop || (showing.contains(place) && !present.contains(window)) {
                    before[window] = isOnDesktop ? (place, trees[place]!) : nil
                    trees[place]!.remove(window)
                }
            }
        }

        let kept = self.windows
        last = last.filter { !present.contains($0.id) && kept.contains($0.id) } + windows

        // Windows that arrive together keep their order on screen.
        let ordered = windows.sorted { ($0.frame.x, $0.frame.y, $0.id) < ($1.frame.x, $1.frame.y, $1.id) }
        var arrivedByPlace: [Place: [WindowID]] = [:]
        for window in ordered {
            let own = screens.filter { $0.desktop.map(spaces[window.id, default: []].contains) ?? false }
            let center = window.frame.center
            let isPlaced = own.contains { trees[place(of: $0)!]?.windows.contains(window.id) ?? false }
            guard !isPlaced,
                let nearest = own.min(by: { $0.frame.distance(to: center) < $1.frame.distance(to: center) })
            else { continue }
            arrivedByPlace[place(of: nearest)!, default: []].append(window.id)
        }

        var frames: [WindowID: Rect] = [:]
        for screen in screens {
            guard let place = place(of: screen) else { continue }
            let area = screen.area.inset(by: padding)
            var tree = trees[place] ?? LayoutTree()
            var arrived = arrivedByPlace[place] ?? []
            // A window gets its old place back if the others haven't changed since it left.
            arrived.removeAll { id in
                guard let old = before.removeValue(forKey: id), old.place == place else { return false }
                var others = old.tree
                others.remove(id)
                guard others == tree else { return false }
                tree = old.tree
                return true
            }
            // The frontmost of the windows that were there already is the one that had focus.
            if var neighbor = windows.first(where: { tree.windows.contains($0.id) })?.id {
                for id in arrived {
                    tree.insert(id, beside: neighbor, in: area, gap: gap)
                    neighbor = id
                }
            } else {
                tree = LayoutTree(arrived, in: area, gap: gap)
            }
            trees[place] = tree
            frames.merge(tree.frames(in: area, gap: gap)) { first, _ in first }
        }
        trees = trees.filter { !$0.value.windows.isEmpty }
        zoomed.formIntersection(self.windows)
        return frames
    }
}
