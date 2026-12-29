import AppKit
import ApplicationServices

/// How much of the Mac skarv may control. The user decides this in System Settings and can change it
/// at any time, so ask again instead of keeping the answer.
public enum Permission: Equatable, Sendable {
    case none
    /// Only apps that the user picked. macOS still reports this as trusted, but skarv needs every app.
    case chosenAppsOnly
    case full

    public static var current: Permission {
        guard AXIsProcessTrusted() else { return .none }
        // Before 27.3 there was only one kind of access.
        guard #available(macOS 27.3, *) else { return .full }
        let options = [
            kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary) ? .full : .chosenAppsOnly
    }

    /// Lets macOS know that skarv wants access, so that it can be picked in System Settings.
    static func request() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @MainActor
    static func openSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
    }
}
