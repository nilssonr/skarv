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
        let config = Result { () throws(ConfigFile.Failure) in try ConfigFile.standard.read() }
        if case .failure(let failure) = config { log.error("Config: \(failure, privacy: .public)") }
        // Without a usable file skarv still works, and `skarv status` says what is wrong.
        let tiler = Tiler(tracker: tracker, config: (try? config.get()) ?? Config())
        tracker.onUpdate = { tiler.update() }
        let shortcuts = Shortcuts((try? config.get())?.shortcuts ?? []) { action in
            switch action {
            case .open(let app, let new): AppLauncher.open(app, new: new)
            case .focus(let direction): tiler.focus(direction)
            case .warp(let direction): tiler.warp(direction)
            }
        }
        shortcuts.start()
        let watcher = PermissionWatcher { permission in
            log.notice("Permission: \(String(describing: permission), privacy: .public)")
            permissionWindow.update(for: permission)
            if permission == .full { tracker.start() } else { tracker.stop() }
        }
        if watcher.permission == .none { Permission.request() }
        watcher.start()

        try CommandSocket.listen(at: folder.appending(path: "socket")) { words in
            do {
                return Reply(
                    succeeded: true, text: answer(try Command(words: words), config, watcher, tracker, tiler, shortcuts))
            } catch {
                return Reply(succeeded: false, text: "\(error)")
            }
        }

        // Opening skarv.app again brings back a permission window that was closed.
        let delegate = AppDelegate { permissionWindow.update(for: watcher.permission) }
        app.delegate = delegate

        withExtendedLifetime((lock, watcher, delegate)) { app.run() }
    }

    private static func answer(
        _ command: Command, _ config: Result<Config, ConfigFile.Failure>, _ watcher: PermissionWatcher,
        _ tracker: WindowTracker, _ tiler: Tiler, _ shortcuts: Shortcuts
    ) -> String {
        switch command {
        case .status:
            watcher.check()
            var problems = shortcuts.problems.map { "Shortcut \($0)" }
            for case .open(let app, _) in ((try? config.get())?.shortcuts ?? []).map(\.action) where AppLauncher.find(app) == nil {
                problems.append("The app \"\(app)\" wasn't found")
            }
            if Shortcuts.isSecureInputOn {
                problems.append("An app has secure input on, for example for a password. Shortcuts may not work until it is off")
            }
            return Status(
                permission: watcher.permission, config: config, problems: problems, windows: tracker.table, tiling: tiler.state
            ).text
        }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let onReopen: () -> Void

    init(onReopen: @escaping () -> Void) {
        self.onReopen = onReopen
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        onReopen()
        return false
    }
}
