/// What an app says about one of its windows.
public struct WindowTraits: Equatable, Sendable {
    public var isStandard: Bool
    public var isResizable: Bool

    public init(isStandard: Bool, isResizable: Bool) {
        self.isStandard = isStandard
        self.isResizable = isResizable
    }

    /// Dialogs, popups and windows with a fixed size are left alone.
    public var canBeTiled: Bool { isStandard && isResizable }
}
