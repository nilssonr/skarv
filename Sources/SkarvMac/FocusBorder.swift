import AppKit
import SkarvCore

/// Draws a line around the window that has the keyboard. It lies outside the window, so it never covers its content.
@MainActor
final class FocusBorder {
    private let focused: () -> WindowID?
    private var style: BorderStyle
    private var panel: NSPanel?
    private var window: WindowID?
    private var watched: Set<WindowID> = []
    private var isWaiting = false

    /// `focused` gives nil when no border should show.
    init(_ style: BorderStyle, focused: @escaping () -> WindowID?) {
        self.style = style
        self.focused = focused
    }

    func start() {
        let failed = PrivateMacOS.onWindowChange { [weak self] change, window in
            // macOS calls this on the main thread, but it doesn't promise that.
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.changed(change, window) }
            } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed(change, window) } }
            }
        }
        if failed { SkarvApp.log.error("macOS doesn't tell when windows move, so the focus border follows them late") }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
    }

    func use(_ new: BorderStyle) {
        guard new != style else { return }
        style = new
        panel?.orderOut(nil)
        panel = nil
        update()
    }

    /// `windows` are all that are on screen. macOS only tells about windows that it was asked about.
    func watch(_ windows: Set<WindowID>) {
        if windows != watched, style.width > 0 {
            watched = windows
            PrivateMacOS.watch(windows)
        }
        update()
    }

    func update() {
        window = style.width > 0 ? focused() : nil
        guard window != nil else {
            panel?.orderOut(nil)
            return
        }
        follow()
    }

    private func changed(_ change: PrivateMacOS.WindowChange, _ window: WindowID) {
        switch change {
        case .frame:
            if window == self.window { follow() }
        case .order:
            // One click can change the order of many windows.
            guard !isWaiting else { return }
            isWaiting = true
            DispatchQueue.main.async {
                self.isWaiting = false
                self.update()
            }
        }
    }

    private func follow() {
        guard let window, let frame = PrivateMacOS.frame(of: window), let main = NSScreen.screens.first else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? Self.makePanel(style)
        self.panel = panel
        let line = frame.insetBy(dx: -style.width, dy: -style.width)
        let place = NSRect(x: line.minX, y: main.frame.maxY - line.maxY, width: line.width, height: line.height)
        if panel.frame != place { panel.setFrame(place, display: true) }
        panel.order(.above, relativeTo: Int(window))
    }

    static func makePanel(_ style: BorderStyle) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        // Mission Control hides transient windows.
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        view.layer!.borderWidth = style.width
        view.layer!.cornerRadius = style.radius + style.width
        view.layer!.borderColor = NSColor(style.color).cgColor
        panel.contentView = view
        return panel
    }
}

extension NSColor {
    convenience init(_ color: Color) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}
