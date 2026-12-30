import CoreGraphics
import Foundation
import SkarvCore

/// Takes one window along to another desktop. The Dock is told that the window is being dragged, and then the macOS
/// shortcut "Switch to Desktop" is pressed. The screen switches too, which can't be avoided.
///
/// The drag must always end, or swipes on the trackpad stop working. A file says that a drag is going on, so that the
/// next start can end it after a crash.
@MainActor
final class WindowDrag {
    private struct Drag: Codable {
        var window: WindowID
        /// The macOS shortcut that was off, and must be turned off again.
        var shortcutToTurnOff: Int32?
    }

    private let file: URL
    private var current: Drag?
    private static let timeout = Duration.seconds(2)

    var isActive: Bool { current != nil }
    /// Called just before the screen begins to switch.
    var onStart: () -> Void = {}

    init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        SkarvApp.log.notice("Ending a window drag from before")
        current = (try? JSONDecoder().decode(Drag.self, from: data)) ?? Drag(window: 0)
        end()
    }

    /// `number` counts the desktops of all displays. Gives the reason if the window wasn't moved.
    func move(_ window: WindowID, to desktop: SpaceID, number: Int) async -> String? {
        guard current == nil else { return "Another window is still moving" }
        guard let shortcut = PrivateMacOS.DesktopShortcut(number) else { return "macOS has no shortcut for desktop \(number)" }
        let drag = Drag(window: window, shortcutToTurnOff: shortcut.isEnabled ? nil : shortcut.id)
        do {
            try JSONEncoder().encode(drag).write(to: file)
        } catch {
            return "The window wasn't moved, because \(file.path) can't be written: \(error.localizedDescription)"
        }
        current = drag
        defer { end() }
        onStart()
        PrivateMacOS.startDrag(of: window)
        // Without the shortcut, the keys would go to the app in front.
        guard shortcut.isEnabled || PrivateMacOS.DesktopShortcut.set(shortcut.id, enabled: true) else {
            return "macOS didn't let skarv turn on the shortcut for desktop \(number)"
        }
        guard shortcut.press() else { return "macOS didn't let skarv press the shortcut for desktop \(number)" }

        let start = ContinuousClock.now
        while ContinuousClock.now - start < Self.timeout {
            try? await Task.sleep(for: .milliseconds(5))
            // skarv may be quitting.
            guard isActive else { return "The move was stopped" }
            let isShowing = PrivateMacOS.displaySpaces()?.contains { $0.current.id == desktop } == true
            if isShowing, PrivateMacOS.spaces(of: window) == [desktop] { return nil }
        }
        return "macOS didn't move the window to desktop \(number)"
    }

    /// Safe to call at any time.
    func end() {
        guard let drag = current else { return }
        current = nil
        PrivateMacOS.endDrag(of: drag.window)
        if let shortcut = drag.shortcutToTurnOff { PrivateMacOS.DesktopShortcut.set(shortcut, enabled: false) }
        do {
            try FileManager.default.removeItem(at: file)
        } catch {
            SkarvApp.log.error("\(self.file.path) can't be removed: \(error.localizedDescription)")
        }
    }
}
