import AppKit
import SkarvCore

/// A colored area over the window that the dragged one will swap places with. It never takes focus or clicks.
@MainActor
final class DropPreview {
    private var panel: NSPanel?

    /// `frame` counts from the top left of the main screen. Nil hides the area.
    func show(_ frame: Rect?, color: Color) {
        guard let frame, let main = NSScreen.screens.first else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        let color = NSColor(color)
        panel.contentView!.layer!.backgroundColor = color.withAlphaComponent(0.3).cgColor
        panel.contentView!.layer!.borderColor = color.cgColor
        panel.setFrame(
            NSRect(x: frame.x, y: main.frame.maxY - frame.y - frame.height, width: frame.width, height: frame.height), display: true)
        panel.orderFrontRegardless()
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // "Hide Others" in another app would hide it for good.
        panel.canHide = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
        let view = NSView()
        view.wantsLayer = true
        view.layer!.borderWidth = 3
        view.layer!.cornerRadius = 10
        panel.contentView = view
        return panel
    }
}
