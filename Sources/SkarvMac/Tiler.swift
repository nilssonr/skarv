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
    /// Sizes that apps refused to go below.
    private var refusals: [WindowID: Size] = [:]
    /// Larger frames that apps chose, until it is clear that they stay. A starting app can just be slow.
    private var unconfirmed: [WindowID: (place: Rect, chosen: Rect, since: Double)] = [:]
    /// Refusals that were accepted at once during a resize. A slow app can be mistaken for one that refuses, so they are
    /// asked again at the next resize.
    private var hasty: Set<WindowID> = []
    private var lastResize = -Double.infinity
    private static let resizeTime = 2.0
    private static let confirmTime = 0.25
    /// Smaller differences are no limit. A terminal rounds to whole characters, for example.
    private static let smallestRefusal = 30.0
    /// A move that waits until the app says which of its windows are open.
    private var waitingMove: (id: UUID, window: ListedWindow, desktop: Int, done: (String?) -> Void)?
    private static let answerTime = 0.5
    private static let settleTime = 0.3
    private static let tabChangeTime = 0.05

    private let drag: WindowDrag

    private struct MouseDrag {
        var window: WindowID
        var action: MouseAction
        var start: Point
        /// At the start.
        var frame: Rect
        /// The place that a tiled window had at the start, or the first one it got after that.
        var place: Rect?
        var corner: Corner
        /// What the app allows, as far as it is known.
        var minimum: Size
        var hasMoved = false
        /// The window that it swaps places with if it is dropped now.
        var target: WindowID?
    }

    /// The window that is dragged with fn now.
    private var mouse: MouseDrag? {
        didSet {
            let frame = mouse?.target.flatMap { places[$0] }
            if frame != previewed { onPreview(frame, config.dropColor) }
            previewed = frame
        }
    }
    private var previewed: Rect?
    /// Called with the place that the dragged window will get, or nil when it goes back to its own.
    var onPreview: (Rect?, Color) -> Void = { _, _ in }
    /// A tiled window that was dropped and is on its way to its place.
    private var returning: (window: WindowID, until: Double)?
    private static let returnTime = 0.5
    /// For the thread that sees the clicks.
    let movable = MovableWindows()

    init(tracker: WindowTracker, config: Config, drag: WindowDrag) {
        self.drag = drag
        self.tracker = tracker
        self.config = config
        layout = Layout(gap: config.gap, padding: config.padding)
        tracker.onClosed = { [weak self] in self?.closed($0) }
        tracker.onNamed = { [weak self] in self?.named($1, by: $0) }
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
        // While a window is dragged to another desktop it is on both.
        guard state == .arranging, !drag.isActive, !isMouseMovingTile else { return }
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
        let onFullScreen = displays.reduce(into: Set<SpaceID>()) { $0.formUnion($1.fullScreen) }
        movable.windows = Set(table.controlledOnScreen.map(\.id).filter { spaces[$0]!.isDisjoint(with: onFullScreen) })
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
        let desktops = spaces.mapValues { $0.subtracting(onFullScreen) }
        // Also has those of a tab that was just closed.
        let oldRefusals = refusals
        confirmRefusals()
        // A tab that was replaced isn't in `windows`, but the layout still needs its size for the new one.
        let shown = Set(windows.map(\.id))
        layout.minimums = layout.minimums.filter { !shown.contains($0.key) && layout.windows.contains($0.key) }
            .merging(minimums(of: windows)) { _, new in new }
        let new = layout.update(screens: screens, windows: windows, spaces: desktops)
        for (tab, before) in layout.tabsBefore where refusals[tab] == nil {
            refusals[tab] = oldRefusals[before]
            if hasty.contains(before) { hasty.insert(tab) }
        }
        hasty.formIntersection(refusals.keys)
        let newTargets = layout.frames(for: new, screens: screens)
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

    /// All windows in the layout, also on desktops that aren't showing.
    var arranged: Set<WindowID> { layout.windows }

    // MARK: Actions

    /// The front window of the app that has the keyboard.
    var focused: WindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return tracker.table.controlledOnScreen.first { $0.app == app }?.id
    }

    /// The window that gets the border. Nil while skarv is paused, during a desktop switch, and for a full screen window.
    var focusedOnDesktop: WindowID? {
        guard state == .arranging, !drag.isActive, ProcessInfo.processInfo.systemUptime - lastSwitch >= Self.settleTime,
            let window = focused, let displays = PrivateMacOS.displaySpaces(),
            // Otherwise a switch has just begun.
            Set(displays.map(\.current.id)) == self.showing
        else { return nil }
        let showing = Set(displays.filter(\.current.isDesktop).map(\.current.id))
        return PrivateMacOS.spaces(of: window).isDisjoint(with: showing) ? nil : window
    }

    /// Gives the app of the window that gets focus.
    @discardableResult func focus(_ direction: Direction) -> AppID? {
        guard let target = neighbor(direction)?.target else { return nil }
        tracker.focus(target)
        return tracker.table.listed[target]?.app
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
        let current = prepareResize(of: window)
        layout.resize(window, direction, by: points, current: current, screens: Self.screens(displays))
        update()
    }

    /// Gives the minimums that belong to the places on screen, and looks up the new ones.
    private func prepareResize(of window: WindowID) -> [WindowID: Size] {
        let now = ProcessInfo.processInfo.systemUptime
        // What the app allows can have changed, for example because a sidebar was hidden. It is asked again.
        if now - lastResize > Self.resizeTime {
            for id in hasty.union([window]) { refusals[id] = nil }
            hasty = []
        }
        lastResize = now
        let current = layout.minimums
        layout.minimums = minimums(of: Array(tracker.table.listed.values))
        return current
    }

    func balance() {
        tracker.compareNow()
        guard state == .arranging, let window = focused, let displays = PrivateMacOS.displaySpaces() else { return }
        layout.balance(desktops: PrivateMacOS.spaces(of: window), screens: Self.screens(displays))
        update()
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

    // MARK: fn + drag

    func handle(_ event: MouseFilter.Event) {
        switch event {
        case .began(let window, let action, let point): beginMouseDrag(of: window, action, at: point)
        case .moved(let point): continueMouseDrag(to: point)
        case .ended(let point):
            continueMouseDrag(to: point)
            endMouseDrag()
        case .cancelled:
            guard let start = mouse?.start else { return }
            continueMouseDrag(to: start)
            mouse?.target = nil
            endMouseDrag()
        }
    }

    private func beginMouseDrag(of window: WindowID, _ action: MouseAction, at point: Point) {
        tracker.compareNow()
        guard state == .arranging, !drag.isActive, let listed = tracker.table.listed[window], listed.isOnScreen,
            let traits = tracker.table.controlled[window]
        else { return }
        if action == .resize {
            guard traits.isResizable, !layout.isZoomed(window) else { return }
            // Every drag asks the app again how small the window can be.
            lastResize = -.infinity
        }
        SkarvApp.log.debug("fn + drag to \(String(describing: action), privacy: .public) started on window \(window), \(self.places[window] == nil ? "without" : "with", privacy: .public) a place")
        let smallest = Size(width: 100, height: 100)
        // Without what the app refused before, because that can have changed, for example when a sidebar was hidden.
        let known = smallest.union(config.minimums.minimum(name: listed.appName, bundle: bundle(of: listed)) ?? smallest)
        // The window may be smaller than that already. It must not grow when the drag starts.
        let minimum = Size(width: min(known.width, listed.frame.width), height: min(known.height, listed.frame.height))
        mouse = MouseDrag(
            window: window, action: action, start: point, frame: listed.frame, place: places[window],
            corner: Corner(of: listed.frame, nearestTo: point), minimum: minimum)
    }

    private func continueMouseDrag(to point: Point) {
        guard let mouse, point != mouse.start || mouse.hasMoved else { return }
        self.mouse!.hasMoved = true
        let change = Point(x: point.x - mouse.start.x, y: point.y - mouse.start.y)
        switch mouse.action {
        case .move:
            var frame = mouse.frame
            frame.x += change.x
            frame.y += change.y
            tracker.place([mouse.window: frame])
            guard places[mouse.window] != nil, let displays = PrivateMacOS.displaySpaces() else { return }
            // A zoomed window covers the others, so nobody can see which one it would swap with.
            self.mouse!.target = layout.isZoomed(mouse.window)
                ? nil : layout.window(at: point, besides: mouse.window, in: places, screens: Self.screens(displays))
        case .resize:
            guard let place = places[mouse.window] else {
                return tracker.place([mouse.window: mouse.frame.moving(mouse.corner, by: change, minimum: mouse.minimum)])
            }
            // The edges move from the place, because the window itself can be somewhere else.
            let start = mouse.place ?? place
            self.mouse!.place = start
            guard let displays = PrivateMacOS.displaySpaces() else { return }
            let current = prepareResize(of: mouse.window)
            let corner = Point(
                x: start.edge(mouse.corner.horizontal) + change.x, y: start.edge(mouse.corner.vertical) + change.y)
            layout.moveCorner(mouse.corner, of: mouse.window, to: corner, current: current, screens: Self.screens(displays))
            update()
        }
    }

    private func endMouseDrag() {
        guard let mouse else { return }
        self.mouse = nil
        SkarvApp.log.debug("fn + drag to \(String(describing: mouse.action), privacy: .public) ended on window \(mouse.window)")
        guard mouse.action == .move, mouse.hasMoved, let place = targets[mouse.window] else { return }
        var wrong = [mouse.window: place]
        if let target = mouse.target, let displays = PrivateMacOS.displaySpaces() {
            let screens = Self.screens(displays)
            if layout.swap(mouse.window, target, screens: screens) {
                // Not with `update`: most of the window can still be on another display, and it would get a place there.
                let old = targets
                places = layout.places(screens: screens)
                targets = layout.frames(for: places, screens: screens)
                wrong = targets.filter { id, place in id == mouse.window || old[id] != place }
            }
        }
        returning = (mouse.window, ProcessInfo.processInfo.systemUptime + Self.returnTime)
        tracker.place(wrong)
    }

    /// The layout waits while a tiled window follows the pointer, and until it is back in its place. It would
    /// otherwise pull the window away, or give it a place on another display that it was dragged across.
    private var isMouseMovingTile: Bool {
        let listed = tracker.table.listed
        if let mouse {
            if listed[mouse.window]?.isOnScreen != true {
                // It was closed, or its desktop no longer shows. Without a target it is put back when it shows again.
                self.mouse = nil
                if mouse.action == .move { targets[mouse.window] = nil }
            } else if mouse.action == .move, places[mouse.window] != nil {
                return true
            }
        }
        guard let back = returning else { return false }
        if let window = listed[back.window], window.isOnScreen, let place = targets[back.window],
            !window.frame.isClose(to: place), ProcessInfo.processInfo.systemUptime < back.until
        {
            return true
        }
        returning = nil
        return false
    }

    /// Tells `done` once if the window was moved, or else the reason why not. An app may have to answer first.
    func move(toDesktop number: Int, done: @escaping (String?) -> Void) {
        move(toDesktop: number, named: nil, done: done)
    }

    /// `named` are the windows that the app says are open, or nil if it wasn't asked yet.
    private func move(toDesktop number: Int, named: Set<WindowID>?, done: @escaping (String?) -> Void) {
        tracker.compareNow()
        let table = tracker.table
        guard state == .arranging, let id = focused, let window = table.listed[id], let displays = PrivateMacOS.displaySpaces()
        else { return done("No window has the keyboard") }
        let own = PrivateMacOS.spaces(of: id)
        guard let display = displays.first(where: { !$0.all.isDisjoint(with: own) }), own.count == 1,
            own.isDisjoint(with: display.fullScreen)
        else { return done("Only a window on one desktop can be moved to another") }
        guard number <= display.desktops.count else {
            return done("There is no desktop \(number). This display has \(display.desktops.count)")
        }
        let target = display.desktops[number - 1]
        guard !own.contains(target) else { return done(nil) }

        // macOS moves all windows of an app together. Dialogs and panels may come along, but not other normal windows.
        // Hidden tabs and helper windows aren't on any desktop.
        let others = table.listed.values.filter {
            $0.app == window.app && $0.id != id && table.controlled[$0.id]?.isStandard != false
                && !PrivateMacOS.spaces(of: $0.id).isEmpty
        }
        let showing = Set(displays.map(\.current.id))
        // These are minimized or hidden, or the app closed them and kept them. Only the app knows.
        let unclear = others.filter { !$0.isOnScreen && !PrivateMacOS.spaces(of: $0.id).isDisjoint(with: showing) }
        let isAlone = others.count == unclear.count && named?.isDisjoint(with: unclear.map(\.id)) != false
        guard isAlone else {
            // macOS numbers the desktops of all displays in a row.
            let numbers = displays.flatMap(\.desktops)
            return dragWindow(window, to: target, number: numbers.firstIndex(of: target)! + 1, done: done)
        }
        if named == nil, !unclear.isEmpty {
            return askBeforeMove(of: window, toDesktop: number, done: done)
        }
        done(moveApp(of: window, to: target))
    }

    private func askBeforeMove(of window: ListedWindow, toDesktop number: Int, done: @escaping (String?) -> Void) {
        endWaitingMove("Another move came first, so the window of \(waitingMove?.window.appName ?? "the app") wasn't moved")
        let id = UUID()
        waitingMove = (id, window, number, done)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerTime) { [weak self] in
            guard let self, self.waitingMove?.id == id else { return }
            // The user has probably moved on.
            self.endWaitingMove("\(window.appName) didn't answer in time, so its window wasn't moved")
        }
        tracker.askForNames(of: window.app)
    }

    private func endWaitingMove(_ problem: String) {
        guard let move = waitingMove else { return }
        waitingMove = nil
        move.done(problem)
    }

    private func named(_ windows: Set<WindowID>?, by app: AppID) {
        guard let move = waitingMove, move.window.app == app else { return }
        guard let windows else { return endWaitingMove("\(move.window.appName) doesn't answer, so its window wasn't moved") }
        checkForOthers()
        if case .paused(let other) = state {
            return endWaitingMove("skarv doesn't control windows while \(other) is running")
        }
        guard focused == move.window.id else {
            return endWaitingMove("The window of \(move.window.appName) lost the keyboard, so it wasn't moved")
        }
        waitingMove = nil
        // Checks everything again, because windows can have opened since the question.
        self.move(toDesktop: move.desktop, named: windows, done: move.done)
    }

    /// Takes only this window along, and shows the other desktop.
    private func dragWindow(_ window: ListedWindow, to target: SpaceID, number: Int, done: @escaping (String?) -> Void) {
        Task {
            let problem = await drag.move(window.id, to: target, number: number)
            if problem == nil {
                SkarvApp.log.debug("Dragged window \(window.id) to space \(target)")
                tracker.focus(window.id)
            }
            tracker.compareNow()
            done(problem)
        }
    }

    private func moveApp(of window: ListedWindow, to target: SpaceID) -> String? {
        let own = PrivateMacOS.spaces(of: window.id)
        guard PrivateMacOS.move(window.app, with: window.id, to: target) else {
            return "macOS didn't move the window of \(window.appName)"
        }
        SkarvApp.log.debug("Moved window \(window.id) to space \(target)")
        // The keyboard would stay with a window that nobody can see.
        let next = tracker.table.controlledOnScreen.first {
            $0.app != window.app && !PrivateMacOS.spaces(of: $0.id).isDisjoint(with: own)
        }
        if let next { tracker.focus(next.id) }
        tracker.compareNow()
        return nil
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

    // MARK: Minimum sizes

    private func minimums(of windows: [ListedWindow]) -> [WindowID: Size] {
        var result: [WindowID: Size] = [:]
        for window in windows {
            let sizes = [
                config.minimums.minimum(name: window.appName, bundle: bundle(of: window)), refusals[window.id],
            ].compactMap(\.self)
            if let first = sizes.first { result[window.id] = sizes.dropFirst().reduce(first) { $0.union($1) } }
        }
        return result
    }

    /// An app kept its window larger than it should be.
    private func refused(_ window: WindowID, place: Rect, chosen: Rect) {
        if let mouse, mouse.window == window, places[window] == nil {
            // The next step of the drag uses this, so that the opposite corner stays where it is.
            if chosen.width - place.width > Self.smallestRefusal { self.mouse!.minimum.width = chosen.width }
            if chosen.height - place.height > Self.smallestRefusal { self.mouse!.minimum.height = chosen.height }
            return
        }
        guard state == .arranging, chosen.width - place.width >= 1 || chosen.height - place.height >= 1 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // While the user resizes, windows are not new, and edges should stop right away.
        if now - lastResize <= Self.resizeTime, learn(window, place: place, chosen: chosen) {
            hasty.insert(window)
            return update()
        }
        if targets[window] == place { unconfirmed[window] = (place, chosen, now) }
    }

    /// Runs before every layout.
    private func confirmRefusals() {
        let listed = tracker.table.listed
        refusals = refusals.filter { listed[$0.key] != nil }
        for (id, refusal) in unconfirmed {
            guard let window = listed[id], targets[id] == refusal.place else {
                unconfirmed[id] = nil
                continue
            }
            guard tracker.listedAt - refusal.since >= Self.confirmTime, window.isOnScreen else { continue }
            unconfirmed[id] = nil
            let (width, height) = (window.frame.width, window.frame.height)
            guard abs(width - refusal.chosen.width) < 1, abs(height - refusal.chosen.height) < 1 else {
                // It changed after the answer. If it is still too large, wait until that size stays.
                if width - refusal.place.width > Self.smallestRefusal || height - refusal.place.height > Self.smallestRefusal {
                    unconfirmed[id] = (refusal.place, window.frame, tracker.listedAt)
                }
                continue
            }
            _ = learn(id, place: refusal.place, chosen: refusal.chosen)
        }
    }

    /// Remembers the width or height that is much larger than the place. Gives false if neither is.
    private func learn(_ window: WindowID, place: Rect, chosen: Rect) -> Bool {
        let size = Size(
            width: chosen.width - place.width > Self.smallestRefusal ? chosen.width : 0,
            height: chosen.height - place.height > Self.smallestRefusal ? chosen.height : 0)
        guard size.width > 0 || size.height > 0 else { return false }
        refusals[window] = size.union(refusals[window] ?? size)
        return true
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
        config.floating.contains(name: window.appName, bundle: bundle(of: window))
    }

    private func bundle(of window: ListedWindow) -> String {
        // An app that macOS doesn't know yet is looked up again next time. Some programs have no identifier.
        if bundles[window.app] == nil, let app = NSRunningApplication(processIdentifier: window.app) {
            bundles[window.app] = app.bundleIdentifier ?? (app.isFinishedLaunching ? "" : nil)
        }
        return bundles[window.app] ?? ""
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
        mouse = nil
        returning = nil
        movable.windows = []
        places = [:]
        targets = [:]
        unconfirmed = [:]
        originals = [:]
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
