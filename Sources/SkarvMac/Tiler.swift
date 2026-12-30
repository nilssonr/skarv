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

    private struct FloatChoice {
        var isFloating: Bool
        /// As it was when it last showed.
        var window: ListedWindow
        /// When it was first missed. That is nil while it shows or is minimized.
        var hiddenAt: Double?
        /// True until it is clear that no other tab took over.
        var mayBeTab = true
    }

    private(set) var state = State.arranging
    private let tracker: WindowTracker
    private var config: Config
    private var layout: Layout
    private var places: [WindowID: Rect] = [:]
    /// The same, except that a zoomed window has the whole desktop.
    private var targets: [WindowID: Rect] = [:]
    /// Windows that the user took out of the layout, or put in although their app floats.
    private var floatingByHand: [WindowID: FloatChoice] = [:]
    /// Where windows were before they got a place.
    private var originals: [WindowID: Rect] = [:]
    private var bundles: [AppID: String] = [:]
    private var lastFocused: WindowID?
    /// The window that gets focus if this one turns out to be closed.
    private var heir: (closed: WindowID, target: WindowID)?
    private var hiddenSince: [WindowID: Double] = [:]
    private var lastCheck = -Double.infinity
    private var showing: Set<SpaceID> = []
    private var lastSwitch = -Double.infinity
    /// Sizes that apps refused to go below. They are forgotten between resizes, because they can change, for
    /// example when a sidebar is hidden.
    private var minimums: [WindowID: Size] = [:]
    private var lastResize = -Double.infinity
    /// The places after the last resize. A busy app can refuse one of them much later.
    private var resized: [WindowID: Rect] = [:]
    /// Windows that got more space since the last resize. For a small difference once is enough, or two windows
    /// could take turns.
    private var grown: Set<WindowID> = []
    private static let resizeTime = 2.0
    private static let settleTime = 0.3
    private static let tabChangeTime = 0.05

    init(tracker: WindowTracker, config: Config) {
        self.tracker = tracker
        self.config = config
        layout = Layout(gap: config.gap, padding: config.padding)
        tracker.onClosed = { [weak self] in self?.closed($0) }
        tracker.onRefused = { [weak self] in self?.refused($0, place: $1, chosen: $2) }
    }

    func use(_ new: Config) {
        if new.floating != config.floating {
            // A window that was toggled back is like its app again, so it follows the new rules.
            floatingByHand = floatingByHand.filter { $0.value.isFloating != isAppFloating($0.value.window) }
        }
        config = new
        layout.gap = new.gap
        layout.padding = new.padding
        // Does nothing without permission. The table is empty then, and an update would drop every layout.
        tracker.compareNow()
    }

    func update() {
        if ProcessInfo.processInfo.systemUptime - lastCheck >= 2 { checkForOthers() }
        guard state == .arranging else { return }
        guard let displays = PrivateMacOS.displaySpaces() else {
            SkarvApp.log.error("macOS didn't tell which desktops are showing")
            return
        }
        let table = tracker.table
        bundles = bundles.filter { app, _ in table.listed.values.contains { $0.app == app } }
        let screens = Self.screens(displays)
        var spaces: [WindowID: Set<SpaceID>] = [:]
        for window in table.listed.values where window.isOnScreen || layout.known.contains(window.id) {
            spaces[window.id] = PrivateMacOS.spaces(of: window.id)
        }
        guard isSettled(displays, onScreen: table.listed.values.filter(\.isOnScreen).map { spaces[$0.id]! }) else { return }

        // Apps answer one by one. Wait for all of them on a new desktop, so that their windows arrive together.
        // A tab that is shown for the first time needs an answer too, before the tab it replaces is taken out.
        let newDesktops = Set(screens.compactMap(\.desktop).filter { !layout.hasWindows(on: $0) })
        let replaced = layout.windows.compactMap { table.listed[$0] }.filter { !$0.isOnScreen }
        let mustWait = table.uncontrolled.contains { window, failure in
            failure == nil && (!spaces[window.id]!.isDisjoint(with: newDesktops) || replaced.contains { window.isAnotherTab(of: $0) })
        }
        if mustWait || isChangingTab(spaces) { return }
        followTabs()
        let windows = table.controlledOnScreen.filter { table.controlled[$0.id]!.canBeTiled && !isFloating($0) }
        // A full screen window comes back to its desktop, so it hasn't moved to another one.
        let fullScreen = displays.reduce(into: Set<SpaceID>()) { $0.formUnion($1.fullScreen) }
        let desktops = spaces.mapValues { $0.subtracting(fullScreen) }
        let new = layout.update(screens: screens, windows: windows, spaces: desktops)
        let newTargets = new.merging(layout.zoomedFrames(screens: screens)) { _, zoomed in zoomed }
        followFocus(showing: Set(screens.compactMap(\.desktop)))
        // A window can turn out to be a dialog after it got a place, also when its desktop no longer shows. It
        // goes back to where it was.
        let released = originals.filter { id, _ in new[id] == nil && table.controlled[id]?.canBeTiled == false }
        guard new != places || newTargets != targets || !released.isEmpty else { return }
        for window in windows where places[window.id] == nil && originals[window.id] == nil { originals[window.id] = window.frame }
        originals = originals.filter { table.listed[$0.key] != nil && released[$0.key] == nil }
        // Also puts back windows that were moved by hand since the last change.
        let wrong = newTargets.filter { id, place in targets[id] != place || table.listed[id]?.frame.isClose(to: place) != true }
        places = new
        targets = newTargets
        tracker.place(wrong.merging(released) { place, _ in place })
    }

    /// When another tab is selected, no tab is on screen for a few milliseconds. The old one isn't on any desktop,
    /// or it is gone if it was closed. Wait a moment before its place is given away, because the new tab should get it.
    private func isChangingTab(_ spaces: [WindowID: Set<SpaceID>]) -> Bool {
        // Not the time now: an app can answer after the wait, but before the window list is read again.
        let listedAt = tracker.listedAt
        let hidden = places.keys.filter { id in
            guard let window = tracker.table.listed[id] else { return true }
            return !window.isOnScreen && spaces[id]?.isEmpty == true
        }
        hiddenSince = Dictionary(uniqueKeysWithValues: hidden.map { ($0, hiddenSince[$0] ?? listedAt) })
        let mustWait = hiddenSince.values.contains { listedAt - $0 < Self.tabChangeTime }
        if mustWait { tracker.compare(after: Self.tabChangeTime) }
        return mustWait
    }

    // MARK: Focus after closing

    /// macOS leaves the keyboard with an app that closed its last window. Then a neighbor gets focus. This is the
    /// only time that skarv moves focus on its own.
    private func followFocus(showing: Set<SpaceID>) {
        let table = tracker.table
        if frontAppHasWindow {
            heir = nil
            lastFocused = focused
            return
        }
        // A closed window can leave the list before its app answers, and the connection may be gone with it.
        if let heir, table.listed[heir.closed] == nil { closed(heir.closed) }
        guard let last = lastFocused else { return }
        lastFocused = nil
        // Another app without windows came to the front, such as Finder or an app that is still starting.
        guard table.listed[last]?.isOnScreen != true else { return }
        // It isn't closed if it is on a desktop that no longer shows.
        let spaces = PrivateMacOS.spaces(of: last)
        guard spaces.isEmpty || !spaces.isDisjoint(with: showing) else { return }
        let recent = table.controlledOnScreen.map(\.id)
        let neighbors = Set(Direction.allCases.compactMap { $0.neighbor(of: last, in: places, recent: recent) })
        guard let target = recent.first(where: neighbors.contains) else { return }
        heir = (last, target)
        tracker.askIfClosed(last)
    }

    private func closed(_ window: WindowID) {
        guard let heir, heir.closed == window else { return }
        self.heir = nil
        // The answer can come late. Focus may have moved by then, or another desktop may be showing.
        guard !frontAppHasWindow, tracker.table.listed[heir.target]?.isOnScreen == true else { return }
        tracker.focus(heir.target)
    }

    /// Also counts windows that skarv doesn't control yet.
    private var frontAppHasWindow: Bool {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return tracker.table.listed.values.contains { $0.app == front && $0.isOnScreen }
    }

    // MARK: Actions

    /// The front window of the app that has the keyboard.
    private var focused: WindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return tracker.table.controlledOnScreen.first { $0.app == app }?.id
    }

    func focus(_ direction: Direction) {
        guard let target = neighbor(direction)?.target else { return }
        tracker.focus(target)
    }

    func warp(_ direction: Direction) {
        guard let (window, target) = neighbor(direction), !layout.isZoomed(window), let displays = PrivateMacOS.displaySpaces(),
            layout.warp(window, direction, to: target, screens: Self.screens(displays))
        else { return }
        update()
    }

    func resize(_ direction: Direction, by points: Double) {
        tracker.compareNow()
        guard state == .arranging, let window = focused, places[window] != nil, !layout.isZoomed(window),
            let displays = PrivateMacOS.displaySpaces()
        else { return }
        startResize()
        layout.resize(window, direction, by: points, minimums: minimums, screens: Self.screens(displays))
        update()
        resized = places
    }

    func balance() {
        tracker.compareNow()
        guard state == .arranging, let window = focused, let displays = PrivateMacOS.displaySpaces() else { return }
        startResize()
        layout.balance(desktops: PrivateMacOS.spaces(of: window), minimums: minimums, screens: Self.screens(displays))
        update()
        resized = places
    }

    func toggle(_ toggle: Action.Toggle) {
        tracker.compareNow()
        guard state == .arranging, let window = focused, let listed = tracker.table.listed[window] else { return }
        switch toggle {
        case .float:
            // Dialogs and windows with a fixed size always float.
            guard tracker.table.controlled[window]?.canBeTiled == true else { return }
            floatingByHand[window] = FloatChoice(isFloating: !isFloating(listed), window: listed)
            update()
        case .zoom:
            layout.toggleZoom(window)
            update()
        case .fullscreen:
            tracker.toggleFullScreen(window)
        }
    }

    /// Another tab of a window is a new window to macOS, and floats if the one before did. The choice moves along,
    /// so that a hidden tab doesn't keep an old one.
    private func followTabs() {
        let table = tracker.table
        let listedAt = tracker.listedAt
        let choices = floatingByHand
        for (id, choice) in choices {
            let now = table.listed[id]
            if let now, now.isOnScreen {
                floatingByHand[id]!.window = now
                floatingByHand[id]!.hiddenAt = nil
                floatingByHand[id]!.mayBeTab = true
                continue
            }
            // A minimized window isn't a hidden tab. It is still on a desktop.
            guard now == nil || (choice.mayBeTab && PrivateMacOS.spaces(of: id).isEmpty) else { continue }
            func isNextTab(_ window: ListedWindow) -> Bool {
                // A window that showed before with a choice of its own isn't a tab that was selected now.
                if let other = choices[window.id], other.hiddenAt == nil { return false }
                return places[window.id] == nil && window.isAnotherTab(of: choice.window)
            }
            if choice.mayBeTab, let tab = table.controlledOnScreen.first(where: isNextTab) {
                floatingByHand[tab.id] = FloatChoice(isFloating: choice.isFloating, window: tab)
                floatingByHand[id] = nil
                layout.tabChanged(from: id, to: tab.id)
                continue
            }
            // The next tab can show a moment later, and its app may have to answer first.
            let hiddenAt = choice.hiddenAt ?? listedAt
            floatingByHand[id]!.hiddenAt = hiddenAt
            let mustWait = listedAt - hiddenAt < Self.tabChangeTime
                || table.uncontrolled.contains { $0.failure == nil && isNextTab($0.window) }
            if mustWait { continue }
            // An app can keep a closed window. A window that opens in its place much later isn't a tab of it.
            floatingByHand[id]!.mayBeTab = false
            if now == nil { floatingByHand[id] = nil }
        }
    }

    private func startResize() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastResize > Self.resizeTime { minimums = [:] }
        lastResize = now
        grown = []
    }

    /// An app kept its window larger than its place, so the window gets more space.
    private func refused(_ window: WindowID, place: Rect, chosen: Rect) {
        let isRecent = ProcessInfo.processInfo.systemUptime - lastResize <= Self.resizeTime
        guard state == .arranging, isRecent || resized[window] == place else { return }
        let extra = (width: chosen.width - place.width, height: chosen.height - place.height)
        guard extra.width >= 1 || extra.height >= 1 else { return }
        // Terminals round to whole characters. That small difference is no limit.
        var minimum = minimums[window] ?? Size(width: 0, height: 0)
        if extra.width > 30 { minimum.width = chosen.width }
        if extra.height > 30 { minimum.height = chosen.height }
        minimums[window] = minimum
        // A newer place is on its way, and gets its own answer.
        guard targets[window] == place, !layout.isZoomed(window), let displays = PrivateMacOS.displaySpaces() else { return }
        // Other windows never take space below a minimum, so a window can get that again after a neighbor took some.
        let isFirstTime = grown.insert(window).inserted
        let size = Size(
            width: isFirstTime || extra.width > 30 ? chosen.width : 0, height: isFirstTime || extra.height > 30 ? chosen.height : 0)
        layout.grow(window, to: size, minimums: minimums, screens: Self.screens(displays))
        update()
        resized = places
    }

    private func neighbor(_ direction: Direction) -> (window: WindowID, target: WindowID)? {
        tracker.compareNow()
        guard state == .arranging, let window = focused else { return nil }
        SkarvApp.log.debug("From window \(window), \(self.places[window] == nil ? "without" : "with", privacy: .public) a place")
        let recent = tracker.table.controlledOnScreen.map(\.id)
        // Just after a switch these are still the places on the desktop before. Focus there would switch back.
        let places = places.filter { tracker.table.listed[$0.key]?.isOnScreen == true }
        if places[window] != nil { return direction.neighbor(of: window, in: places, recent: recent).map { (window, $0) } }
        // Windows that float can be left with the shortcuts too.
        guard let frame = tracker.table.listed[window]?.frame else { return nil }
        return direction.neighbor(ofFloating: window, at: frame, in: places, recent: recent).map { (window, $0) }
    }

    private func isFloating(_ window: ListedWindow) -> Bool {
        floatingByHand[window.id]?.isFloating ?? isAppFloating(window)
    }

    private func isAppFloating(_ window: ListedWindow) -> Bool {
        // An app that macOS doesn't know yet is looked up again next time. Some programs have no identifier.
        if bundles[window.app] == nil, let app = NSRunningApplication(processIdentifier: window.app) {
            bundles[window.app] = app.bundleIdentifier ?? (app.isFinishedLaunching ? "" : nil)
        }
        return config.floating.contains(name: window.appName, bundle: bundles[window.app] ?? "")
    }

    /// While the desktop is changing, and in Mission Control, macOS also lists windows of other desktops, and
    /// positions are wrong. A change right then would damage a layout.
    private func isSettled(_ displays: [DisplaySpaces], onScreen: [Set<SpaceID>]) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let showing = Set(displays.map(\.current.id))
        // System windows can be on spaces that no display lists. They say nothing about a switch.
        let known = displays.reduce(into: Set<SpaceID>()) { $0.formUnion($1.all) }
        let hasOthers = onScreen.contains { !$0.isDisjoint(with: known) && $0.isDisjoint(with: showing) }
        if showing != self.showing || hasOthers {
            self.showing = showing
            lastSwitch = now
        }
        return now - lastSwitch >= Self.settleTime
    }

    /// Looks for other window managers now. `update` only does it every two seconds.
    func checkForOthers() {
        lastCheck = ProcessInfo.processInfo.systemUptime
        let new = OtherWindowManager.running().map(State.paused) ?? .arranging
        guard new != state else { return }
        state = new
        SkarvApp.log.notice("Tiling: \(String(describing: new), privacy: .public)")
        layout = Layout(gap: config.gap, padding: config.padding)
        places = [:]
        targets = [:]
        originals = [:]
        resized = [:]
        tracker.cancelPlaces()
    }

    /// The main screen comes first. Coordinates have their origin at the top left of the main screen, as in
    /// the Accessibility API, while AppKit counts from the bottom left.
    private static func screens(_ displays: [DisplaySpaces]) -> [Screen] {
        guard let main = NSScreen.screens.first else { return [] }
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? ScreenID else { return nil }
            func fromTopLeft(_ rect: CGRect) -> Rect {
                Rect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            }
            // One display in the list stands for all screens if they don't have separate spaces.
            let current = (displays.first { $0.display == uuid(of: id) } ?? displays.first)?.current
            return Screen(
                id: id, frame: fromTopLeft(screen.frame), area: fromTopLeft(screen.visibleFrame),
                desktop: current?.isDesktop == true ? current?.id : nil)
        }
    }
}

private func uuid(of screen: ScreenID) -> String? {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(screen)?.takeRetainedValue() else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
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
