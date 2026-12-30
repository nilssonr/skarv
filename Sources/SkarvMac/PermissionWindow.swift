import AppKit

/// Explains which permission is missing and where to give it. Closes itself once skarv has it.
@MainActor
final class PermissionWindow {
    private var window: NSWindow?

    func update(for permission: Permission) {
        window?.close()
        window = nil
        guard let text = Self.text(for: permission) else { return }
        let window = Self.makeWindow(title: text.title, steps: text.steps)
        window.center()
        window.orderFrontRegardless()
        self.window = window
    }

    static func text(for permission: Permission) -> (title: String, steps: String)? {
        switch permission {
        case .full:
            nil
        case .none:
            (
                "skarv needs permission to arrange your windows",
                """
                \(stepsForFirstAccess)

                \(reason)
                """
            )
        case .chosenAppsOnly:
            (
                "skarv needs access to all apps",
                """
                skarv can only control the apps you chose, so it can't arrange the others around them.

                1. Open System & App Protection Override in System Settings.
                2. Click skarv in the list.
                3. Turn on Control Your Entire Mac and All Apps.

                \(reason)
                """
            )
        }
    }

    private static let reason = """
        macOS warns that skarv will be able to read and control everything. It has no smaller permission that \
        covers the windows of all apps. skarv uses it only to find, focus, move and resize windows, and to notice \
        when you hold fn and drag one or press left shift twice.

        Until you allow it, skarv doesn't move any windows.
        """

    private static var stepsForFirstAccess: String {
        // 27.3 split Device Control and Data Access into two settings and changed how apps are added.
        guard #available(macOS 27.3, *) else {
            return """
                1. Open Device Control and Data Access in System Settings.
                2. Turn on skarv. If it isn't in the list, add it first.
                """
        }
        return """
            1. Open System & App Protection Override in System Settings.
            2. Click the add button and choose skarv.
            3. Choose Override System Protections.
            """
    }

    private static func makeWindow(title: String, steps: String) -> NSWindow {
        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .preferredFont(forTextStyle: .title2)
        let body = NSTextField(wrappingLabelWithString: steps)
        let button = NSButton(title: "Open System Settings", target: SettingsOpener.shared, action: #selector(SettingsOpener.open))
        button.keyEquivalent = "\r"

        let stack = NSStackView(views: [heading, body, button])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(20, after: body)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 24, right: 24)
        let width = 400.0
        for label in [heading, body] {
            label.preferredMaxLayoutWidth = width
            label.widthAnchor.constraint(equalToConstant: width).isActive = true
        }

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "skarv"
        window.isReleasedWhenClosed = false
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        return window
    }
}

private final class SettingsOpener: NSObject {
    @MainActor static let shared = SettingsOpener()

    @MainActor @objc func open() {
        Permission.openSettings()
    }
}
