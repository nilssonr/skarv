/// Notices that another desktop shows, and waits until macOS is done. While the desktop is changing, and in Mission
/// Control, macOS also lists windows of other desktops, and positions are wrong. A change right then would damage a layout.
public struct DesktopSwitch: Sendable {
    static let settleTime = 0.3

    /// The space that shows on every display, as of the last update.
    public private(set) var showing: Set<SpaceID> = []
    private var last = -Double.infinity

    public init() {}

    /// `known` are the spaces of all displays, and `windows` has the spaces of each window that macOS lists as on screen.
    public mutating func update(showing: Set<SpaceID>, known: Set<SpaceID>, windows: [Set<SpaceID>], at time: Double) {
        // System windows can be on spaces that no display lists. They say nothing about a switch.
        let hasOthers = windows.contains { !$0.isDisjoint(with: known) && $0.isDisjoint(with: showing) }
        guard showing != self.showing || hasOthers else { return }
        self.showing = showing
        last = time
    }

    public func isSettled(at time: Double) -> Bool { time - last >= Self.settleTime }

    /// When the wait ends, or nil if there is none.
    public func nextCheck(after time: Double) -> Double? { isSettled(at: time) ? nil : last + Self.settleTime }
}
