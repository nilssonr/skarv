import ApplicationServices
import CPrivateMacOS
import Foundation
import SkarvCore
import Synchronization

/// A call to the Accessibility API that didn't succeed.
struct AccessibilityError: Error, Equatable {
    let code: AXError
}

/// The only file that calls private macOS functions.
enum PrivateMacOS {
    static func windowNumber(of element: AXUIElement) throws(AccessibilityError) -> CGWindowID {
        var number = CGWindowID()
        let error = _AXUIElementGetWindow(element, &number)
        guard error == .success else { throw AccessibilityError(code: error) }
        return number
    }

    /// Gives nil when macOS doesn't answer in the form that is expected.
    static func displaySpaces() -> [DisplaySpaces]? {
        guard let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] else { return nil }
        var result: [DisplaySpaces] = []
        for display in displays {
            guard let name = display["Display Identifier"] as? String,
                let current = (display["Current Space"] as? [String: Any]).flatMap(space),
                let all = display["Spaces"] as? [[String: Any]]
            else { return nil }
            let spaces = all.compactMap(space)
            result.append(
                DisplaySpaces(
                    display: name, current: current, desktops: spaces.filter(\.isDesktop).map(\.id), all: Set(spaces.map(\.id)),
                    fullScreen: Set(spaces.filter { !$0.isDesktop }.map(\.id))))
        }
        return result
    }

    private static func space(_ info: [String: Any]) -> DisplaySpaces.Space? {
        guard let id = info["ManagedSpaceID"] as? SpaceID, let type = info["type"] as? Int else { return nil }
        return DisplaySpaces.Space(id: id, isDesktop: type == 0)
    }

    /// Empty when macOS doesn't know, for example because the window was just closed.
    static func spaces(of window: WindowID) -> Set<SpaceID> {
        let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [NSNumber(value: window)] as CFArray)
        return Set(spaces as? [SpaceID] ?? [])
    }

    /// The window that a click here would go to. Takes far less than a millisecond, and works on every thread.
    static func window(at point: CGPoint) -> WindowID? {
        var (point, pointInWindow, window, owner) = (point, CGPoint.zero, CGWindowID(), Int32())
        let error = CGSFindWindowAndOwner(CGSMainConnectionID(), 0, 1, 0, &point, &pointInWindow, &window, &owner)
        return error == .success && window != 0 ? window : nil
    }

    /// Nil if the window is gone.
    static func frame(of window: WindowID) -> CGRect? {
        var frame = CGRect.zero
        return CGSGetWindowBounds(CGSMainConnectionID(), window, &frame) == .success ? frame : nil
    }

    enum WindowChange {
        /// It moved or was resized. This also comes during the movement.
        case frame
        case order
    }

    private static let windowChanged = Mutex<(@Sendable (WindowChange, WindowID) -> Void)?>(nil)

    /// Only for the windows given to `watch`. Gives true if macOS refused.
    static func onWindowChange(_ handler: @escaping @Sendable (WindowChange, WindowID) -> Void) -> Bool {
        windowChanged.withLock { $0 = handler }
        let errors = [806, 807, 808].map { event in
            CGSRegisterConnectionNotifyProc(
                CGSMainConnectionID(),
                { event, data, length, _, _ in
                    guard let data, length >= MemoryLayout<WindowID>.size else { return }
                    let handler = PrivateMacOS.windowChanged.withLock { $0 }
                    handler?(event == 808 ? .order : .frame, data.loadUnaligned(as: WindowID.self))
                }, event, nil)
        }
        return errors.contains { $0 != .success }
    }

    static func watch(_ windows: Set<WindowID>) {
        let windows = Array(windows)
        let error = CGSRequestNotificationsForWindows(CGSMainConnectionID(), windows, Int32(windows.count))
        if error != .success { SkarvApp.log.error("macOS doesn't tell about changes of windows: error \(error.rawValue)") }
    }

    static func startDrag(of window: WindowID) { CoreDockSendDragWindowMessage(1, window) }

    static func endDrag(of window: WindowID) { CoreDockSendDragWindowMessage(2, window) }

    /// The shortcut of macOS that shows a desktop.
    struct DesktopShortcut {
        var id: Int32
        var isEnabled: Bool
        private var key: CGKeyCode
        private var modifiers: CGEventFlags

        init?(_ number: Int) {
            guard (1...16).contains(number) else { return nil }
            id = Int32(117 + number)
            var (character, key, modifiers) = (UInt16(0), UInt16(0), UInt32(0))
            guard CGSGetSymbolicHotKeyValue(id, &character, &key, &modifiers) == .success, key != .max else { return nil }
            isEnabled = CGSIsSymbolicHotKeyEnabled(id)
            self.key = key
            self.modifiers = CGEventFlags(rawValue: UInt64(modifiers))
        }

        /// Gives false if macOS refused.
        @discardableResult
        static func set(_ id: Int32, enabled: Bool) -> Bool {
            let error = CGSSetSymbolicHotKeyEnabled(id, enabled)
            if error != .success {
                SkarvApp.log.error("macOS shortcut \(id) can't be turned \(enabled ? "on" : "off", privacy: .public): error \(error.rawValue)")
            }
            return error == .success
        }

        func press() -> Bool {
            let source = CGEventSource(stateID: .hidSystemState)
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            else { return false }
            for event in [down, up] {
                event.flags = modifiers
                event.post(tap: .cghidEventTap)
            }
            return true
        }
    }

    /// Moves all windows of an app to another desktop, without showing that desktop. Gives false if macOS refused.
    static func move(_ app: AppID, with window: WindowID, to desktop: SpaceID) -> Bool {
        let error = CGSProcessAssignToSpace(CGSMainConnectionID(), app, desktop)
        // Otherwise new windows of the app would open there too.
        let endError = CGSProcessAssignToSpace(CGSMainConnectionID(), app, 0)
        if error != .success || endError != .success {
            SkarvApp.log.error("Moving app \(app) to space \(desktop): errors \(error.rawValue) and \(endError.rawValue)")
        }
        // This takes a few milliseconds.
        for _ in 1...50 {
            if spaces(of: window) == [desktop] { return true }
            usleep(2000)
        }
        return false
    }
}

/// The spaces of one display, or of all displays when they don't have separate spaces.
struct DisplaySpaces {
    struct Space {
        var id: SpaceID
        /// Other spaces belong to full screen apps.
        var isDesktop: Bool
    }

    var display: String
    var current: Space
    /// In the order of Mission Control.
    var desktops: [SpaceID]
    var all: Set<SpaceID>
    /// The ones in `all` that belong to full screen apps.
    var fullScreen: Set<SpaceID>
}
