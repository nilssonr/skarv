/// Keeps at most one extra check waiting. Something that keeps asking for one, such as Mission Control, would otherwise
/// let them pile up.
public struct PendingCheck: Sendable {
    private var due: Double?

    public init() {}

    /// Gives true if a timer must be set for this time. One that comes sooner is enough, because every check asks again for
    /// what it still needs.
    public mutating func request(at time: Double) -> Bool {
        if let due, due <= time { return false }
        due = time
        return true
    }

    /// Call this when a timer fires, with the time that it was set for. Gives false if a sooner one replaced it.
    public mutating func fires(_ time: Double) -> Bool {
        guard due == time else { return false }
        due = nil
        return true
    }
}
