/// Apps whose windows are never tiled.
public struct FloatingApps: Equatable, Sendable {
    /// Names or bundle identifiers.
    public var apps: Set<String>

    /// System Settings has a fixed width, so it doesn't fit in a layout.
    public init(_ apps: Set<String> = ["com.apple.systempreferences"]) {
        self.apps = apps
    }

    public func contains(name: String, bundle: String) -> Bool {
        apps.contains(name) || apps.contains(bundle)
    }
}
