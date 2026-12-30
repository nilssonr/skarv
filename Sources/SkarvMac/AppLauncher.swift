import AppKit

/// Finds and opens apps, without a shell.
@MainActor
enum AppLauncher {
    private static let folders = [
        "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        "/System/Library/CoreServices", URL.homeDirectory.appending(path: "Applications").path,
    ]

    static func find(_ app: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { return url }
        for folder in folders {
            let url = URL(filePath: folder).appending(path: "\(app).app")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        // An app in another folder, or with another name in the user's language.
        return NSWorkspace.shared.runningApplications.first { $0.localizedName == app }?.bundleURL
    }

    /// The name that Finder shows, also for a bundle identifier.
    static func name(of app: String) -> String {
        guard let url = find(app) else { return app }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    static func open(_ app: String, new: Bool) {
        guard let url = find(app) else {
            SkarvApp.log.error("The app \"\(app, privacy: .public)\" wasn't found")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = new
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            guard let error else { return }
            SkarvApp.log.error("\"\(app, privacy: .public)\" can't be opened: \(error.localizedDescription, privacy: .public)")
        }
    }
}
