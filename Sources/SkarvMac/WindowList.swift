import CoreGraphics
import Foundation
import SkarvCore

/// The system's own list of windows. It is complete and doesn't depend on whether apps answer.
enum WindowList {
    /// Gives nil when macOS doesn't return a list.
    static func read() -> [ListedWindow]? {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        return list.compactMap(window)
    }

    private static func window(_ info: [String: Any]) -> ListedWindow? {
        guard
            // Layer 0 is where normal windows are. Menus, the Dock and overlays are in other layers.
            info[kCGWindowLayer as String] as? Int == 0,
            let id = info[kCGWindowNumber as String] as? WindowID,
            let app = info[kCGWindowOwnerPID as String] as? AppID,
            let bounds = info[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        // A transparent window still exists, so it stays in the list, but nobody can see it.
        let isVisible = (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
        return ListedWindow(
            id: id, app: app, appName: info[kCGWindowOwnerName as String] as? String ?? "app \(app)", frame: Rect(frame),
            isOnScreen: isVisible && info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}

extension Rect {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}
