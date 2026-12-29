import AppKit
import SkarvCore

/// Keeps the windows on screen in the places that the layout gives them.
@MainActor
final class Tiler {
    enum State: Equatable {
        case arranging
        /// Two window managers would move the same windows back and forth.
        case paused(because: String)
    }

    private(set) var state = State.arranging
    private let tracker: WindowTracker
    private var layout = Layout()
    private var places: [WindowID: Rect] = [:]
    private var lastCheck = -Double.infinity

    init(tracker: WindowTracker) {
        self.tracker = tracker
    }

    func update() {
        checkForOthers()
        guard state == .arranging else { return }
        let table = tracker.table
        // Apps answer one by one. Wait for all of them at the start, so that their windows arrive together.
        // A tab that is shown for the first time needs an answer too, before the tab it replaces is taken out.
        let replaced = places.keys.compactMap { table.listed[$0] }.filter { !$0.isOnScreen }
        let mustWait = table.uncontrolled.contains { window, failure in
            failure == nil && (places.isEmpty || replaced.contains { window.isAnotherTab(of: $0) })
        }
        if mustWait { return }
        let windows = table.controlledOnScreen.filter { table.controlled[$0.id]?.canBeTiled == true }
        let new = layout.update(screens: Self.screens(), windows: windows)
        guard new != places else { return }
        // Also puts back windows that were moved by hand since the last change.
        let wrong = new.filter { id, place in places[id] != place || table.listed[id]?.frame.isClose(to: place) != true }
        places = new
        tracker.place(wrong)
    }

    private func checkForOthers() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastCheck >= 2 else { return }
        lastCheck = now
        let new = OtherWindowManager.running().map(State.paused) ?? .arranging
        guard new != state else { return }
        state = new
        SkarvApp.log.notice("Tiling: \(String(describing: new), privacy: .public)")
        layout = Layout()
        places = [:]
        tracker.cancelPlaces()
    }

    /// The main screen comes first. Coordinates have their origin at the top left of the main screen, as in
    /// the Accessibility API, while AppKit counts from the bottom left.
    private static func screens() -> [Screen] {
        guard let main = NSScreen.screens.first else { return [] }
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? ScreenID else { return nil }
            func fromTopLeft(_ rect: CGRect) -> Rect {
                Rect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            }
            return Screen(id: id, frame: fromTopLeft(screen.frame), area: fromTopLeft(screen.visibleFrame))
        }
    }
}

enum OtherWindowManager {
    private static let names: Set<String> = ["yabai", "AeroSpace", "Amethyst", "rift", "glide", "OmniWM", "KiwiDesk"]

    /// The name of another tiling window manager that is running now.
    static func running() -> String? {
        var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
        var buffer = [CChar](repeating: 0, count: 64)
        for id in ids.prefix(Int(max(0, count))) {
            let length = Int(proc_name(id, &buffer, UInt32(buffer.count)))
            guard length > 0 else { continue }
            let name = String(decoding: buffer.prefix(length).map(UInt8.init(bitPattern:)), as: UTF8.self)
            if names.contains(name) { return name }
        }
        return nil
    }
}
