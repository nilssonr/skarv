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
        guard #available(macOS 27.3, *) else { return isRefused ? .none : .full }
        let options = [
            kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications
        ]
        guard AXIsProcessTrustedWithOptions(options as CFDictionary) else { return .chosenAppsOnly }
        return isRefused ? .none : .full
    }

    /// After `tccutil reset`, macOS still tells a running app that it is trusted, but refuses all it asks for. The Dock
    /// always runs, so it is asked for something small. Other errors, for example when it is busy, say nothing.
    private static var isRefused: Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        var role: CFTypeRef?
        let element = AXUIElementCreateApplication(dock.processIdentifier)
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .apiDisabled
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
