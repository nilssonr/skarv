/// A key that opens the cheat sheet when it is pressed twice.
public enum SheetKey: String, CaseIterable, Sendable {
    case lshift, rshift, lctrl, rctrl, lalt, ralt, lcmd, rcmd

    /// "left shift"
    public var name: String {
        (rawValue.first == "l" ? "left " : "right ") + rawValue.dropFirst()
    }
}

/// Notices that a modifier key is pressed twice in a row and nothing else happens.
public struct DoublePress: Sendable {
    /// Seconds between the two presses, and for how long the second may be held.
    static let limit = 0.3

    private var held: Set<SheetKey> = []
    /// `count` is 1 or 2.
    private var press: (count: Int, time: Double)?

    public init() {}

    /// True after a press that may become a double one. `cancel` must then be called for every other key and every click.
    public var isWaiting: Bool { press != nil }

    public mutating func cancel() { press = nil }

    /// Call this for every change of the modifier keys. `held` are the ones that are down now, and `others` is true if fn or a
    /// mouse button is down too. Returns true when the key comes up after the second press, so that a capital letter right after a
    /// single press doesn't count.
    public mutating func changed(_ key: SheetKey, held: Set<SheetKey>, others: Bool = false, at time: Double) -> Bool {
        let before = self.held
        self.held = held
        guard !others, held.isSubset(of: [key]), before.isSubset(of: [key]) else {
            press = nil
            return false
        }
        guard held != before else { return false }
        if let last = press, time - last.time > Self.limit { press = nil }
        if held.isEmpty {
            guard press?.count == 2 else { return false }
            press = nil
            return true
        }
        press = (press == nil ? 1 : 2, time)
        return false
    }
}
