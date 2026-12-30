import Foundation
import SkarvCore

/// The text of `skarv status`.
struct Status {
    var permission: Permission
    var config: LoadedConfig
    var problems: [String] = []
    var windows = WindowTable()
    var tiling = Tiler.State.arranging
    var macOS = ProcessInfo.processInfo.operatingSystemVersionString

    var text: String {
        var lines = [
            "skarv \(skarvVersion) is running",
            "macOS: \(macOS)",
            "Permission: \(permissionText)",
            "Config: \(configText)",
        ]
        lines += problems.map { "Problem: \($0)" }
        guard permission == .full else { return lines.joined(separator: "\n") }

        switch tiling {
        case .arranging: lines.append("Arranging windows: yes")
        case .paused(let other): lines.append("Arranging windows: no, because \(other) is running")
        }
        let uncontrolled = windows.uncontrolled
        lines.append("Windows on screen: \(windows.controlledOnScreen.count + uncontrolled.count)")
        if !uncontrolled.isEmpty {
            lines.append("Not under control: \(uncontrolled.count)")
            for (window, failure) in uncontrolled {
                let size = "\(Int(window.frame.width))x\(Int(window.frame.height))"
                lines.append("  \(window.appName), window \(window.id), \(size): \(reason(failure))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private var configText: String {
        switch config.failure {
        case nil: "in use, with \(config.config.shortcuts.count) shortcuts"
        case .missing(let path): "using \(config.source), because \(ConfigFile.Failure.missing(path: path))"
        case _?: "using \(config.source), because the file has a problem"
        }
    }

    private var permissionText: String {
        switch permission {
        case .none: "missing. skarv can't control any windows"
        case .chosenAppsOnly: "only for the apps you chose. skarv needs all apps"
        case .full: "full access"
        }
    }

    private func reason(_ failure: ControlFailure?) -> String {
        switch failure {
        case nil: "asking the app"
        case .timedOut: "the app doesn't answer"
        case .refused: "macOS refused access to the app"
        case .notNamedByApp: "the app doesn't name it as one of its windows"
        case .other(let code): "Accessibility error \(code)"
        }
    }
}
