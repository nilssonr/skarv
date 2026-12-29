import Foundation
import SkarvCore

/// The text of `skarv status`.
struct Status {
    var permission: Permission
    var macOS = ProcessInfo.processInfo.operatingSystemVersionString

    var text: String {
        """
        skarv \(skarvVersion) is running
        macOS: \(macOS)
        Permission: \(permissionText)
        """
    }

    private var permissionText: String {
        switch permission {
        case .none: "missing. skarv can't control any windows"
        case .chosenAppsOnly: "only for the apps you chose. skarv needs all apps"
        case .full: "full access"
        }
    }
}
