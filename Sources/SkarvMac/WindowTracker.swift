import AppKit
import SkarvCore

/// Keeps the table of windows up to date. New windows come from events of the apps, and from comparing the
/// table with the system's window list, because apps don't report every window.
@MainActor
final class WindowTracker {
    static let interval = 0.25
    static let answerTimeout: Float = 0.25

    private(set) var table = WindowTable()
    /// When the window list in the table was read.
    private(set) var listedAt = -Double.infinity
    /// Windows that macOS or the app didn't let skarv move, with the Accessibility error.
    private var notPlaced: [WindowID: Int32] = [:]
    private var connections: [AppID: AppConnection] = [:]
    private var timer: Timer?
    private var pending = PendingCheck()
    /// Only while skarv has full permission.
    var isRunning: Bool { timer != nil }
    /// Called after every comparison, and when skarv gained control of windows.
    var onUpdate: () -> Void = {}
    var onClosed: (WindowID) -> Void = { _ in }
    var onNamed: (AppID, Set<WindowID>?) -> Void = { _, _ in }
    var onRefused: (WindowID, _ place: Rect, _ chosen: Rect) -> Void = { _, _, _ in }

    func start() {
        guard timer == nil else { return }
        // Applies to every element in this process.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.answerTimeout)
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.compare() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        compare()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for connection in connections.values { connection.stop() }
        connections = [:]
        table = WindowTable()
        notPlaced = [:]
    }

    /// The names of the apps with one of these windows that couldn't be moved, and one of the errors for each.
    func appsNotPlaced(among windows: Set<WindowID>) -> [(name: String, error: Int32)] {
        let windows = notPlaced.keys.filter(windows.contains).sorted().compactMap { table.listed[$0] }
        return Dictionary(windows.map { ($0.appName, notPlaced[$0.id]!) }) { first, _ in first }.sorted { $0.key < $1.key }
            .map { ($0.key, $0.value) }
    }

    private func compare() {
        guard let windows = readList() else { return }
        table.endClosing(at: listedAt)
        table.update(windows)
        let windowsByApp = Dictionary(grouping: table.listed.values, by: \.app)
        for (app, connection) in connections where windowsByApp[app] == nil {
            connection.stop()
            connections[app] = nil
        }
        for (app, wanted) in table.windowsToAskAbout(at: ProcessInfo.processInfo.systemUptime) {
            connection(to: app).ask(for: wanted, existing: Set(windowsByApp[app, default: []].map(\.id)))
        }
        checkArrivals()
        onUpdate()
    }

    private func checkArrivals() {
        if let next = table.nextCheck(after: ProcessInfo.processInfo.systemUptime) { compare(at: next) }
    }

    /// Nil is not the same as a list without windows, which would drop every window from the table.
    private func readList() -> [ListedWindow]? {
        let now = ProcessInfo.processInfo.systemUptime
        guard let windows = WindowList.read() else {
            SkarvApp.log.error("macOS didn't give the window list")
            return nil
        }
        listedAt = now
        return windows.filter { $0.app != getpid() }
    }

    func place(_ places: [WindowID: Rect]) {
        for (app, group) in Dictionary(grouping: places, by: { table.listed[$0.key]?.app }) {
            guard let app else { continue }
            connections[app]?.place(Dictionary(uniqueKeysWithValues: group.map { ($0.key, $0.value) }))
        }
    }

    func focus(_ window: WindowID) {
        guard let app = table.listed[window]?.app else { return }
        SkarvApp.log.debug("Focus window \(window)")
        for (other, connection) in connections where other != app { connection.cancelFocus() }
        connections[app]?.focus(window)
    }

    func toggleFullScreen(_ window: WindowID) {
        guard let app = table.listed[window]?.app else { return }
        connections[app]?.toggleFullScreen(window)
    }

    func askIfClosed(_ window: WindowID) {
        guard let app = table.listed[window]?.app else { return onClosed(window) }
        connections[app]?.askIfClosed(window)
    }

    /// The answer goes to `onNamed`.
    func askForNames(of app: AppID) {
        guard let connection = connections[app] else { return onNamed(app, nil) }
        connection.askForNames()
    }

    /// Reads the window list now, before an action that depends on it.
    func compareNow() {
        if timer != nil { compare() }
    }

    /// Compares once more at this system uptime, for when the timer would be too late.
    func compare(at time: Double) {
        guard pending.request(at: time) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, time - ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.pending.fires(time), self.timer != nil else { return }
            self.compare()
        }
    }

    func cancelPlaces() {
        for connection in connections.values { connection.cancelPlaces() }
    }

    private func connection(to app: AppID) -> AppConnection {
        if let connection = connections[app] { return connection }
        let id = UUID()
        let connection = AppConnection(id: id, app: app) { [weak self] report in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(report, from: id, of: app) } }
        }
        connections[app] = connection
        connection.start()
        return connection
    }

    private func handle(_ report: AppConnection.Report, from connection: UUID, of app: AppID) {
        // A connection that was stopped can still have a report on its way.
        guard connections[app]?.id == connection else { return }
        switch report {
        case .gainedControl(let windows):
            let before = table.controlled
            table.gainedControl(of: windows, readList: readList)
            for id in table.controlled.keys where before[id] == nil { SkarvApp.log.debug("Found window \(id)") }
            checkArrivals()
            onUpdate()
        case .closing(let window):
            guard table.closes(window, at: ProcessInfo.processInfo.systemUptime) else { return }
            SkarvApp.log.debug("Window \(window) is closing")
            compare()
        case .closed(let window):
            onClosed(window)
        case .named(let windows):
            onNamed(app, windows)
        case .lostControl(let window):
            table.lostControl(of: window)
        case .failed(let windows, let failure):
            table.failed(windows, failure)
        case .refused(let window, let place, let chosen):
            onRefused(window, place, chosen)
        case .notPlaced(let window, let error):
            // Also for windows outside the layout, which get no message on screen.
            if let error, notPlaced[window] != error {
                SkarvApp.log.error("Window \(window) can't be placed: Accessibility error \(error)")
            }
            notPlaced[window] = error
        }
    }
}
