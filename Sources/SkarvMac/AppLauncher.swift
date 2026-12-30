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

    /// Gives the reason if the app can't be opened.
    static func open(_ app: String, new: Bool) async -> String? {
        guard let url = find(app) else {
            return notFound(app)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = new
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            return nil
        } catch {
            return "\"\(app)\" can't be opened: \(error.localizedDescription)"
        }
    }

    static func notFound(_ app: String) -> String {
        "The app \"\(app)\" wasn't found. Check its name in the config, or use its bundle identifier."
    }
}
