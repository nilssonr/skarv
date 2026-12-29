import AppKit
import os

@MainActor
public enum SkarvApp {
    static let log = Logger(subsystem: "dev.robinnilsson.skarv", category: "app")

    /// Runs skarv in the background until it is told to quit.
    public static func run() throws {
        let lock = try InstanceLock(at: .applicationSupportDirectory.appending(path: "skarv/lock"))
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let permissionWindow = PermissionWindow()
        let watcher = PermissionWatcher { permission in
            log.notice("Permission: \(String(describing: permission), privacy: .public)")
            permissionWindow.update(for: permission)
        }
        if watcher.permission == .none { Permission.request() }
        watcher.start()

        withExtendedLifetime((lock, watcher)) { app.run() }
    }
}
