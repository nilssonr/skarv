import AppKit
import SkarvCore
import os

@MainActor
public enum SkarvApp {
    nonisolated static let log = Logger(subsystem: "dev.robinnilsson.skarv", category: "app")
    public nonisolated static let folder = URL.applicationSupportDirectory.appending(path: "skarv")

    /// Runs skarv in the background until it is told to quit.
    public static func run() throws {
        let lock = try InstanceLock(at: folder.appending(path: "lock"))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let permissionWindow = PermissionWindow()
        let tracker = WindowTracker()
        // Without a usable file skarv still works, and `skarv status` says what is wrong.
        let config = ConfigWatcher(.standard)
        let drag = WindowDrag(file: folder.appending(path: "drag.json"))
        let tiler = Tiler(tracker: tracker, config: config.loaded.config, drag: drag)
        let border = FocusBorder(
            config.loaded.config.border, focused: { tiler.focusedOnDesktop }, refresh: { tracker.compareNow() })
        var onTrackerUpdate = {}
        tracker.onUpdate = {
            tiler.update()
            border.watch(Set(tracker.table.listed.values.filter(\.isOnScreen).map(\.id)))
            onTrackerUpdate()
        }
        border.start()
        // It would slide away with the old desktop, while the window stays on screen.
        drag.onStart = { border.update() }
        let preview = DropPreview()
        tiler.onPreview = { preview.show($0, color: $1) }
        let mouse = Mouse(movable: tiler.movable) { tiler.handle($0) }
        // Tells `done` the reason if the action can't be done.
        let perform = { (action: Action, done: @escaping (String?) -> Void) in
            switch action {
            case .open(let app, let new):
                Task { done(await AppLauncher.open(app, new: new)) }
                return
            case .focus(let direction): tiler.focus(direction)
            case .navigate(let direction):
                let last = NSWorkspace.shared.frontmostApplication?.processIdentifier
                // In another window of the same process, it could be the tmux that the user leaves.
                if let app = tiler.focus(direction), app != last { Tmux.enter(app, going: direction) }
            case .warp(let direction): tiler.warp(direction)
            case .resize(let direction, let points): tiler.resize(direction, by: points)
            case .balance: tiler.balance()
            case .toggle(let toggle): tiler.toggle(toggle)
            case .move(let desktop): return tiler.move(toDesktop: desktop, done: done)
            }
            done(nil)
        }
        let problems = Problems()
        let problemPanel = ProblemPanel { problems.dismiss($0) }
        problems.onChange = { problemPanel.show(problems.visible, on: screen(of: tiler.focused)) }
        let shortcuts = Shortcuts(config.loaded.config.shortcuts, perform: { action in
            let done = problems.startAction()
            if case .open = action {} else {
                guard tracker.isRunning else { return done(noPermissionText) }
                if case .paused(let other) = tiler.state { return done(pausedText(other)) }
            }
            perform(action, done)
        })
        let findProblems = {
            var found = [config.loaded.problem].compactMap(\.self) + shortcuts.problems
            // Without permission nothing checks whether the other one still runs.
            if tracker.isRunning, case .paused(let other) = tiler.state {
                found.append(
                    "\(other) is running, so skarv doesn't arrange windows. Quit \(other), and keep it from starting at login. "
                        + "Or stop skarv with `skarv quit`.")
            }
            if mouse.hasFailed {
                found.append(
                    "macOS doesn't let skarv see clicks and modifier keys, so fn + drag and the cheat sheet don't work. "
                        + "Shortcuts still do. skarv tries again every second.")
            }
            found += tracker.appsNotPlaced(among: tiler.arranged).map { app, error in
                "skarv can't move a window of \(app) (Accessibility error \(error)). It still arranges the others. Restart \(app), "
                    + "or let it float with [[float]] in the config."
            }
            problems.update(found)
        }
        shortcuts.onRegister = findProblems
        shortcuts.start()
        let sheet = CheatSheetPanel()
        let closeSheet = {
            shortcuts.onEscape(nil)
            sheet.close()
        }
        let showSheet = {
            guard let screen = screen(of: tiler.focused) else { return }
            let config = config.loaded.config
            sheet.show(CheatSheet(config.shortcuts, appName: AppLauncher.name), key: config.sheetKey, on: screen)
            shortcuts.onEscape(closeSheet)
        }
        mouse.sheetKey = config.loaded.config.sheetKey
        mouse.onDoublePress = { if sheet.isOpen { closeSheet() } else { showSheet() } }
        config.onChange = {
            tiler.use($0.config)
            border.use($0.config.border)
            shortcuts.use($0.config.shortcuts)
            mouse.sheetKey = $0.config.sheetKey
            if sheet.isOpen { showSheet() }
            findProblems()
            // Otherwise it would look as if the file was accepted this time.
            if let problem = $0.problem { problems.showAgain(problem) }
        }
        onTrackerUpdate = findProblems
        config.start()
        let watcher = PermissionWatcher { permission in
            log.notice("Permission: \(String(describing: permission), privacy: .public)")
            permissionWindow.update(for: permission)
            if permission == .full {
                tracker.start()
                mouse.start()
            } else {
                mouse.stop()
                tracker.stop()
                border.update()
                closeSheet()
            }
            findProblems()
        }
        if watcher.permission == .none { Permission.request() }
        watcher.start()

        try CommandSocket.listen(at: folder.appending(path: "socket")) { words in
            do {
                switch try Command(words: words) {
                case .status:
                    return Reply(succeeded: true, text: status(config.loaded, watcher, tracker, tiler, problems))
                case .quit:
                    // The answer goes out first.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { app.terminate(nil) }
                    return Reply(succeeded: true, text: "")
                case .perform(let action):
                    watcher.check()
                    guard watcher.permission == .full else {
                        return Reply(succeeded: false, text: noPermissionText)
                    }
                    tiler.checkForOthers()
                    if case .paused(let other) = tiler.state {
                        return Reply(succeeded: false, text: pausedText(other))
                    }
                    let problem = await withCheckedContinuation { answer in perform(action) { answer.resume(returning: $0) } }
                    return Reply(succeeded: problem == nil, text: problem ?? "")
                }
            } catch {
                return Reply(succeeded: false, text: "\(error)")
            }
        }

        // Opening skarv.app again brings back a permission window that was closed.
        let delegate = AppDelegate(
            onReopen: { permissionWindow.update(for: watcher.permission) }, onQuit: { drag.end() })
        app.delegate = delegate
        let signals = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { app.terminate(nil) } }
            source.resume()
            return source
        }

        withExtendedLifetime((lock, config, watcher, delegate, signals)) { app.run() }
    }

    private static let noPermissionText = "skarv doesn't have full permission to control windows. See `skarv status`"

    private static func pausedText(_ other: String) -> String { "skarv doesn't control windows while \(other) is running" }

    /// The display that has most of the window, or else the one with the menu bar.
    private static func screen(of window: WindowID?) -> NSScreen? {
        guard let main = NSScreen.screens.first else { return nil }
        guard let window, var frame = PrivateMacOS.frame(of: window) else { return main }
        frame.origin.y = main.frame.maxY - frame.maxY
        func shared(_ screen: NSScreen) -> Double {
            let part = screen.frame.intersection(frame)
            return part.width * part.height
        }
        return NSScreen.screens.max { shared($0) < shared($1) }
    }

    private static func status(
        _ loaded: LoadedConfig, _ watcher: PermissionWatcher,
        _ tracker: WindowTracker, _ tiler: Tiler, _ current: Problems
    ) -> String {
        watcher.check()
        var problems = current.all
        for case .open(let app, _) in loaded.config.shortcuts.map(\.action) where AppLauncher.find(app) == nil {
            if !problems.contains(AppLauncher.notFound(app)) { problems.append(AppLauncher.notFound(app)) }
        }
        if Shortcuts.isSecureInputOn {
            problems.append("An app has secure input on, for example for a password. Shortcuts may not work until it is off")
        }
        return Status(
            permission: watcher.permission, config: loaded, problems: problems, windows: tracker.table, tiling: tiler.state
        ).text
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let onReopen: () -> Void
    private let onQuit: () -> Void

    init(onReopen: @escaping () -> Void, onQuit: @escaping () -> Void) {
        self.onReopen = onReopen
        self.onQuit = onQuit
    }

    func applicationWillTerminate(_ notification: Notification) {
        onQuit()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        onReopen()
        return false
    }
}
