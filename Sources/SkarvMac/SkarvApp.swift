import AppKit

@MainActor
public enum SkarvApp {
    /// Runs skarv in the background until it is told to quit.
    public static func run() throws {
        let lock = try InstanceLock(at: .applicationSupportDirectory.appending(path: "skarv/lock"))
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(lock) { app.run() }
    }
}
