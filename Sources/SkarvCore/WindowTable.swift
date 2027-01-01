public typealias WindowID = UInt32
public typealias AppID = Int32

/// A window in the system's own window list. Being in the list doesn't mean that skarv can control it.
public struct ListedWindow: Equatable, Sendable {
    public var id: WindowID
    public var app: AppID
    public var appName: String
    public var frame: Rect
    public var isOnScreen: Bool

    public init(id: WindowID, app: AppID, appName: String, frame: Rect, isOnScreen: Bool) {
        self.id = id
        self.app = app
        self.appName = appName
        self.frame = frame
        self.isOnScreen = isOnScreen
    }

    /// macOS doesn't tell which windows are tabs of each other, but they have the same app and frame.
    public func isAnotherTab(of other: ListedWindow) -> Bool {
        id != other.id && app == other.app && frame.isClose(to: other.frame)
    }
}

/// Why skarv can't control a window. These are kept apart, because a busy app is not the same as an app
/// without windows.
public enum ControlFailure: Equatable, Sendable {
    case timedOut
    case refused
    /// The app answered, but the window wasn't among the ones it named.
    case notNamedByApp
    case other(code: Int32)
}

/// Compares the system's window list with the windows skarv can control. A window leaves the table only
/// when the system no longer lists it, never because an app didn't answer.
public struct WindowTable: Sendable {
    public private(set) var listed: [WindowID: ListedWindow] = [:]
    public private(set) var controlled: [WindowID: WindowTraits] = [:]
    private var frontToBack: [WindowID] = []
    private var failures: [WindowID: ControlFailure] = [:]
    private var retries: [WindowID: Retry] = [:]
    /// When the last question was asked before the window was controlled. An app can take long to answer.
    private var recheckStart: [WindowID: Double] = [:]

    /// Windows that were reported before they were on screen, and how often to look for them again. That takes macOS a few
    /// hundredths of a second.
    private var arriving: [WindowID: Int] = [:]
    static let arrivalStep = 0.02
    static let arrivalChecks = 5

    /// Windows that their app has closed, and when it said so. macOS keeps showing them for a moment while they fade.
    private var closing: [WindowID: Double] = [:]
    static let closingTime = 1.0

    /// Some apps say what kind of window it is only a moment after it opened.
    private static let recheckTime = 1.25

    public init() {}

    /// Takes over a new window list, which goes from front to back.
    public mutating func update(_ windows: [ListedWindow]) {
        listed = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        closing = closing.filter { listed[$0.key]?.isOnScreen == true }
        for id in closing.keys { listed[id]!.isOnScreen = false }
        frontToBack = windows.map(\.id)
        controlled = controlled.filter { listed[$0.key] != nil }
        failures = failures.filter { listed[$0.key] != nil }
        retries = retries.filter { listed[$0.key]?.isOnScreen == true }
        recheckStart = recheckStart.filter { listed[$0.key] != nil }
    }

    /// An app closed a window that macOS still shows. It counts as no longer on screen from now on. Gives false if that
    /// changes nothing.
    public mutating func closes(_ window: WindowID, at time: Double) -> Bool {
        guard listed[window]?.isOnScreen == true else { return false }
        listed[window]!.isOnScreen = false
        closing[window] = time
        return true
    }

    /// Call this before an update. A window that is still on screen after a while wasn't closed.
    public mutating func endClosing(at time: Double) {
        closing = closing.filter { time - $0.value < Self.closingTime }
    }

    public func isClosing(_ window: WindowID) -> Bool { closing[window] != nil }

    /// True if another tab may take over the place of a window that is closing. macOS doesn't tell which windows are tabs.
    public func isClosingTab(_ id: WindowID) -> Bool {
        guard isClosing(id), let window = listed[id] else { return false }
        return listed.values.contains { $0.isAnotherTab(of: window) && !$0.isOnScreen && !isClosing($0.id) }
    }

    /// An app can report a new window before it is in the list. Then `readList` gets a new one, or nil if macOS doesn't give it.
    public mutating func gainedControl(of windows: [WindowID: WindowTraits], readList: () -> [ListedWindow]? = { nil }) {
        if windows.keys.contains(where: { listed[$0] == nil }), let list = readList() { update(list) }
        for (id, traits) in windows where listed[id] != nil {
            if controlled[id] == nil { arriving[id] = Self.arrivalChecks }
            controlled[id] = traits
            failures[id] = nil
            retries[id] = nil
        }
    }

    /// When to look again for a window that was reported but isn't on screen yet. Nil if there is none, or if it takes too long.
    public mutating func nextCheck(after time: Double) -> Double? {
        arriving = arriving.filter { listed[$0.key]?.isOnScreen == false && $0.value > 0 }.mapValues { $0 - 1 }
        return arriving.isEmpty ? nil : time + Self.arrivalStep
    }

    /// An app no longer accepts what skarv had for a window, so ask again.
    public mutating func lostControl(of window: WindowID) {
        controlled[window] = nil
    }

    public mutating func failed(_ windows: Set<WindowID>, _ failure: ControlFailure) {
        for id in windows where listed[id] != nil && controlled[id] == nil { failures[id] = failure }
    }

    /// The windows on screen that skarv should ask their apps about now. Each one is asked about again
    /// until it is controlled: quickly at first, then less often. New windows are also asked about again
    /// after they are controlled, in case the first answer was too early.
    public mutating func windowsToAskAbout(at time: Double) -> [AppID: Set<WindowID>] {
        var result: [AppID: Set<WindowID>] = [:]
        for window in listed.values {
            guard window.isOnScreen else {
                // Its app isn't asked now, so the time starts again when the window is back.
                if let start = recheckStart[window.id], time - start <= Self.recheckTime { recheckStart[window.id] = time }
                continue
            }
            if controlled[window.id] != nil {
                let start = recheckStart[window.id] ?? time
                recheckStart[window.id] = start
                if time - start <= Self.recheckTime { result[window.app, default: []].insert(window.id) }
                continue
            }
            var retry = retries[window.id] ?? Retry()
            guard retry.isDue(at: time) else { continue }
            retries[window.id] = retry
            recheckStart[window.id] = time
            result[window.app, default: []].insert(window.id)
        }
        return result
    }

    /// Windows on screen that aren't controlled, with the reason if there is one yet.
    public var uncontrolled: [(window: ListedWindow, failure: ControlFailure?)] {
        listed.values
            .filter { $0.isOnScreen && controlled[$0.id] == nil }
            .sorted { ($0.appName, $0.id) < ($1.appName, $1.id) }
            .map { ($0, failures[$0.id]) }
    }

    /// From front to back.
    public var controlledOnScreen: [ListedWindow] {
        frontToBack.compactMap { listed[$0] }.filter { $0.isOnScreen && controlled[$0.id] != nil }
    }
}

private struct Retry {
    static let quickAttempts = 8
    static let shortest = 0.25
    static let longest = 4.0

    private var attempts = 0
    private var next = -Double.infinity

    mutating func isDue(at time: Double) -> Bool {
        guard time >= next else { return false }
        attempts += 1
        let doublings = Double(max(0, attempts - Self.quickAttempts))
        // Slightly less than the delay, so that a timer that is a little early doesn't skip a turn.
        next = time + min(Self.shortest * pow2(doublings), Self.longest) * 0.9
        return true
    }

    private func pow2(_ exponent: Double) -> Double {
        exponent >= 10 ? 1024 : Double(1 << Int(exponent))
    }
}
