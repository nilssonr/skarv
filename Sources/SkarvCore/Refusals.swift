/// The sizes that apps refused to go below. An app that is starting can just be slow, so a refusal only counts when the
/// window keeps its size.
public struct Refusals: Sendable {
    /// Smaller differences are no limit. A terminal rounds to whole characters, for example.
    public static let smallest = 30.0
    static let confirmTime = 0.25
    static let resizeTime = 2.0

    public private(set) var sizes: [WindowID: Size] = [:]
    /// Also has those of a tab that was just closed.
    private var sizesBefore: [WindowID: Size] = [:]
    private var unconfirmed: [WindowID: (place: Rect, chosen: Rect, since: Double)] = [:]
    /// Refusals that were accepted at once during a resize. A slow app can be mistaken for one that refuses, so they are
    /// asked again at the next resize.
    private var hasty: Set<WindowID> = []
    private var lastResize = -Double.infinity

    public init() {}

    /// Call this for every step of a resize. What the app allows can have changed since the one before, for example because
    /// a sidebar was hidden, so it is asked again.
    public mutating func resizes(_ window: WindowID, at time: Double) {
        if time - lastResize > Self.resizeTime {
            for id in hasty.union([window]) { sizes[id] = nil }
            hasty = []
        }
        lastResize = time
    }

    /// The next step belongs to another resize, even if it comes soon.
    public mutating func endResize() { lastResize = -.infinity }

    /// An app kept its window larger than its place. Gives true if that counts at once. `target` is where the window should
    /// be now, which can be another place already.
    public mutating func refused(_ window: WindowID, place: Rect, chosen: Rect, target: Rect?, at time: Double) -> Bool {
        guard chosen.width - place.width >= 1 || chosen.height - place.height >= 1 else { return false }
        // While the user resizes, windows are not new, and edges should stop right away.
        if time - lastResize <= Self.resizeTime, learn(window, place: place, chosen: chosen) {
            hasty.insert(window)
            return true
        }
        if target == place { unconfirmed[window] = (place, chosen, time) }
        return false
    }

    /// Call this before every layout, with all windows that exist and where they should be. `listedAt` is when `listed` was read.
    public mutating func confirm(listed: [WindowID: ListedWindow], targets: [WindowID: Rect], listedAt: Double) {
        sizesBefore = sizes
        sizes = sizes.filter { listed[$0.key] != nil }
        for (id, refusal) in unconfirmed {
            guard let window = listed[id], targets[id] == refusal.place else {
                unconfirmed[id] = nil
                continue
            }
            guard listedAt - refusal.since >= Self.confirmTime, window.isOnScreen else { continue }
            unconfirmed[id] = nil
            let (width, height) = (window.frame.width, window.frame.height)
            guard abs(width - refusal.chosen.width) < 1, abs(height - refusal.chosen.height) < 1 else {
                // It changed after the answer. If it is still too large, wait until that size stays.
                if width - refusal.place.width > Self.smallest || height - refusal.place.height > Self.smallest {
                    unconfirmed[id] = (refusal.place, window.frame, listedAt)
                }
                continue
            }
            _ = learn(id, place: refusal.place, chosen: refusal.chosen)
        }
    }

    /// Call this after every layout. A tab needs the same size as the one it replaced, which can be gone already.
    public mutating func follow(tabsBefore: [WindowID: WindowID]) {
        for (tab, before) in tabsBefore where sizes[tab] == nil {
            sizes[tab] = sizesBefore[before]
            if hasty.contains(before) { hasty.insert(tab) }
        }
        hasty.formIntersection(sizes.keys)
    }

    /// When the next refusal can be confirmed, or nil if none waits. One that is overdue, such as that of a hidden window,
    /// has no time of its own.
    public func nextCheck(after time: Double) -> Double? {
        unconfirmed.values.map { $0.since + Self.confirmTime }.filter { $0 > time }.min()
    }

    public mutating func forgetUnconfirmed() { unconfirmed = [:] }

    /// Remembers the width or height that is much larger than the place. Gives false if neither is.
    private mutating func learn(_ window: WindowID, place: Rect, chosen: Rect) -> Bool {
        let size = Size(
            width: chosen.width - place.width > Self.smallest ? chosen.width : 0,
            height: chosen.height - place.height > Self.smallest ? chosen.height : 0)
        guard size.width > 0 || size.height > 0 else { return false }
        sizes[window] = size.union(sizes[window] ?? size)
        return true
    }
}
