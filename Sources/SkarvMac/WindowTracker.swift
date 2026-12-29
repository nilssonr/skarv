import AppKit
import SkarvCore

/// Keeps the table of windows up to date. New windows come from events of the apps, and from comparing the
/// table with the system's window list, because apps don't report every window.
@MainActor
final class WindowTracker {
    static let interval = 0.25
    static let answerTimeout: Float = 0.25

    private(set) var table = WindowTable()
    private var connections: [AppID: AppConnection] = [:]
    private var timer: Timer?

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
    }

    private func compare() {
        table.update(WindowList.read().filter { $0.app != getpid() })
        let windowsByApp = Dictionary(grouping: table.listed.values, by: \.app)
        for (app, connection) in connections where windowsByApp[app] == nil {
            connection.stop()
            connections[app] = nil
        }
        for (app, wanted) in table.windowsToAskAbout(at: ProcessInfo.processInfo.systemUptime) {
            connection(to: app).ask(for: wanted, existing: Set(windowsByApp[app, default: []].map(\.id)))
        }
    }

    private func connection(to app: AppID) -> AppConnection {
        if let connection = connections[app] { return connection }
        let connection = AppConnection(app: app) { [weak self] report in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(report) } }
        }
        connections[app] = connection
        connection.start()
        return connection
    }

    private func handle(_ report: AppConnection.Report) {
        guard timer != nil else { return }
        switch report {
        case .gainedControl(let windows):
            let before = table.controlled
            table.gainedControl(of: windows)
            for id in table.controlled.subtracting(before) { SkarvApp.log.debug("Found window \(id)") }
        case .failed(let windows, let failure):
            table.failed(windows, failure)
        }
    }
}
