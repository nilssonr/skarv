import ApplicationServices
import SkarvCore
import Synchronization

/// Talks to one app through the Accessibility API, on its own thread, so that an app that hangs only holds
/// up itself. Accessibility elements never leave the thread. Only window numbers do.
final class AppConnection: Thread, @unchecked Sendable {
    enum Report: Sendable {
        case gainedControl([WindowID: WindowTraits])
        case lostControl(WindowID)
        /// The app closed a window. macOS can still show it for a moment.
        case closing(WindowID)
        /// An answer to `askIfClosed`. Nothing is reported if the window is only minimized or hidden.
        case closed(WindowID)
        /// An answer to `askForNames`: the windows the app names. It leaves out closed windows, and often those on
        /// other desktops. Nil if the app doesn't answer.
        case named(Set<WindowID>?)
        case failed(Set<WindowID>, ControlFailure)
        /// The app chose another frame than the place it was given.
        case refused(WindowID, place: Rect, chosen: Rect)
        /// macOS or the app didn't let skarv move the window. Nil means that it works again.
        case notPlaced(WindowID, error: Int32?)
    }

    private struct Shared {
        /// Requests that wait for a busy app are merged into one, so that they don't build up a queue.
        var request: Request?
        /// Where windows should go. A newer place for a window replaces one that wasn't used yet.
        var places: [WindowID: Rect] = [:]
        /// The window that should get focus. Only the last one matters.
        var focus: (window: WindowID, asked: ContinuousClock.Instant)?
        var fullScreen: (window: WindowID, asked: ContinuousClock.Instant)?
        var maybeClosed: WindowID?
        var mustName = false
        var runLoop: CFRunLoop?
        var isStopped = false
    }

    private struct Request {
        var wanted: Set<WindowID>
        var existing: Set<WindowID>
    }

    let id: UUID
    private let app: AppID
    private let report: @Sendable (Report) -> Void
    private let shared = Mutex(Shared())

    // Used only on this thread.
    private var elements: [WindowID: AXUIElement] = [:]
    private var element: AXUIElement!
    private var observer: AXObserver?
    /// The elements that report when their window is closed.
    private var watched: [WindowID: AXUIElement] = [:]
    private var source: CFRunLoopSource!
    private var mustTryAgain = false
    /// How often a window that can't be moved yet was tried.
    private var attempts: [WindowID: Int] = [:]
    private static let maximumAttempts = 10
    private var notPlaced: Set<WindowID> = []
    /// Kept until the app accepts that it is turned on again.
    private var pausedUI: EnhancedUI?

    init(id: UUID, app: AppID, report: @escaping @Sendable (Report) -> Void) {
        self.id = id
        self.app = app
        self.report = report
        super.init()
        name = "app \(app)"
    }

    /// Asks for control of windows. `existing` are all windows the app has, so that others can be forgotten.
    func ask(for wanted: Set<WindowID>, existing: Set<WindowID>) {
        shared.withLock {
            let waiting = $0.request?.wanted ?? []
            $0.request = Request(wanted: wanted.union(waiting).intersection(existing), existing: existing)
        }
        wake()
    }

    func place(_ places: [WindowID: Rect]) {
        shared.withLock { $0.places.merge(places) { _, new in new } }
        wake()
    }

    func focus(_ window: WindowID) {
        shared.withLock { $0.focus = (window, .now) }
        wake()
    }

    func toggleFullScreen(_ window: WindowID) {
        shared.withLock { $0.fullScreen = (window, .now) }
        wake()
    }

    /// An app can keep a closed window. In the window list it looks the same as a minimized one.
    func askIfClosed(_ window: WindowID) {
        shared.withLock { $0.maybeClosed = window }
        wake()
    }

    func askForNames() {
        shared.withLock { $0.mustName = true }
        wake()
    }

    /// Focus moved to another app, so an older request must not take it back later.
    func cancelFocus() {
        shared.withLock { $0.focus = nil }
    }

    /// Forgets places that weren't used yet, for example because the app is busy.
    func cancelPlaces() {
        shared.withLock { $0.places = [:] }
    }

    func stop() {
        shared.withLock { $0.isStopped = true }
        wake()
    }

    private func wake() {
        shared.withLock {
            guard let runLoop = $0.runLoop else { return }
            CFRunLoopSourceSignal(source)
            CFRunLoopWakeUp(runLoop)
        }
    }

    override func main() {
        element = AXUIElementCreateApplication(app)
        var context = CFRunLoopSourceContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        context.perform = { Unmanaged<AppConnection>.fromOpaque($0!).takeUnretainedValue().work() }
        source = CFRunLoopSourceCreate(nil, 0, &context)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        shared.withLock { $0.runLoop = CFRunLoopGetCurrent() }

        work()
        while !shared.withLock({ $0.isStopped }) {
            let result = CFRunLoopRunInMode(.defaultMode, mustTryAgain ? 0.1 : .infinity, true)
            if result == .timedOut { work() }
        }
        shared.withLock { $0.runLoop = nil }
        CFRunLoopSourceInvalidate(source)
    }

    private func work() {
        focusWindow()
        changeFullScreen()
        handleRequest()
        placeWindows()
        checkIfClosed()
        nameWindows()
    }

    private func nameWindows() {
        let mustName = shared.withLock { shared in
            defer { shared.mustName = false }
            return shared.mustName
        }
        guard mustName else { return }
        report(.named((try? readWindows().get()).map { Set($0.keys) }))
    }

    private func checkIfClosed() {
        guard let id = shared.withLock({ $0.maybeClosed.take() }), let window = elements[id] else { return }
        var isHidden: CFTypeRef?
        let hiddenError = AXUIElementCopyAttributeValue(element, kAXHiddenAttribute as CFString, &isHidden)
        if hiddenError == .cannotComplete { return askAgain(id) }
        if isHidden as? Bool == true { return }
        var isMinimized: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &isMinimized) {
        case .invalidUIElement: report(.closed(id))
        case .success where isMinimized as? Bool == false: report(.closed(id))
        case .cannotComplete: askAgain(id)
        default: break
        }
    }

    /// The app is busy, for example because it saves what was in the window. A newer question goes first.
    private func askAgain(_ id: WindowID) {
        shared.withLock { if $0.maybeClosed == nil { $0.maybeClosed = id } }
        mustTryAgain = true
    }

    private func focusWindow() {
        guard let (id, asked) = shared.withLock({ $0.focus.take() }) else { return }
        // The app was busy, and the user has probably moved on.
        guard ContinuousClock.now - asked < .milliseconds(500) else {
            return SkarvApp.log.info("Window \(id) didn't get focus, because its app was busy")
        }
        if elements[id] == nil, case .success(let found) = readWindows() { elements[id] = found[id] }
        guard var window = elements[id] else { return SkarvApp.log.error("Window \(id) can't get focus: its app doesn't name it") }
        // The window first, so that the app comes to the front with the right one.
        var mainError = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        // The element can be out of date, as in `setFrame`.
        if mainError == .invalidUIElement, case .success(let found) = readWindows(), let new = found[id] {
            elements[id] = new
            window = new
            mainError = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        let errors = [
            mainError,
            AXUIElementPerformAction(window, kAXRaiseAction as CFString),
            AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue),
        ].filter { $0 != .success }
        if !errors.isEmpty {
            SkarvApp.log.error("Window \(id) didn't take focus: Accessibility errors \(errors.map(\.rawValue), privacy: .public)")
        }
    }

    private func changeFullScreen() {
        guard let (id, asked) = shared.withLock({ $0.fullScreen.take() }) else { return }
        guard ContinuousClock.now - asked < .milliseconds(500) else {
            return SkarvApp.log.info("Window \(id) didn't change to or from full screen, because its app was busy")
        }
        if elements[id] == nil, case .success(let found) = readWindows() { elements[id] = found[id] }
        guard var window = elements[id] else {
            return SkarvApp.log.error("Window \(id) can't change to or from full screen: its app doesn't name it")
        }
        var value: CFTypeRef?
        var error = AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value)
        // The element can be out of date, as in `setFrame`.
        if error == .invalidUIElement, case .success(let found) = readWindows(), let new = found[id] {
            elements[id] = new
            window = new
            error = AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value)
        }
        if error == .success {
            error = AXUIElementSetAttributeValue(
                window, "AXFullScreen" as CFString, value as? Bool == true ? kCFBooleanFalse : kCFBooleanTrue)
        }
        if error != .success {
            SkarvApp.log.error("Window \(id) can't change to or from full screen: Accessibility error \(error.rawValue)")
        }
    }

    private func placeWindows() {
        mustTryAgain = false
        let hasPlaces = shared.withLock { !$0.places.isEmpty }
        guard hasPlaces || pausedUI != nil else { return }
        if hasPlaces && pausedUI == nil { pausedUI = EnhancedUI.pause(for: element) }
        defer {
            if let paused = pausedUI {
                if paused.resume() { pausedUI = nil } else { mustTryAgain = true }
            }
        }
        var postponed: Set<WindowID> = []
        // One at a time, so that a newer place that arrives in between is used right away.
        while let (id, place) = shared.withLock({ $0.isStopped ? nil : $0.places.first { !postponed.contains($0.key) } }) {
            switch setFrame(place, of: id) {
            case .success(let chosen):
                attempts[id] = nil
                if notPlaced.remove(id) != nil { report(.notPlaced(id, error: nil)) }
                if let chosen { report(.refused(id, place: place, chosen: chosen)) }
            case .failure(let error) where error.code == .cannotComplete:
                // The app is busy. The place stays, unless it is replaced or cancelled.
                mustTryAgain = true
                return
            case .failure(let error) where error.code == .invalidUIElement:
                elements[id] = nil
                report(.lostControl(id))
            case .failure(let error) where error.code == .attributeUnsupported && attempts[id, default: 0] < Self.maximumAttempts:
                // An app that is still starting can show a window before it can be moved.
                attempts[id, default: 0] += 1
                postponed.insert(id)
                mustTryAgain = true
                continue
            case .failure(let error):
                attempts[id] = nil
                notPlaced.insert(id)
                report(.notPlaced(id, error: error.code.rawValue))
            }
            shared.withLock { if $0.places[id] == place { $0.places[id] = nil } }
        }
    }

    /// Asks the app for the window once more if its element is missing or out of date. The window would
    /// otherwise lose its place in the layout. Gives `invalidUIElement` if the app doesn't name it.
    private func setFrame(_ place: Rect, of id: WindowID) -> Result<Rect?, AccessibilityError> {
        if let window = elements[id] {
            let result = window.setFrame(place)
            guard case .failure(let error) = result, error.code == .invalidUIElement else { return result }
        }
        switch readWindows() {
        case .success(let found):
            guard let window = found[id] else { return .failure(AccessibilityError(code: .invalidUIElement)) }
            elements[id] = window
            return window.setFrame(place)
        case .failure(let error):
            return .failure(error)
        }
    }

    private func handleRequest() {
        guard let request = shared.withLock({ $0.request.take() }) else { return }
        observeNewWindows()
        elements = elements.filter { request.existing.contains($0.key) }
        watched = watched.filter { request.existing.contains($0.key) }
        attempts = attempts.filter { request.existing.contains($0.key) }

        var missing = request.wanted.subtracting(elements.keys)
        var failure = ControlFailure.notNamedByApp
        if !missing.isEmpty {
            switch readWindows() {
            case .success(let found): elements.merge(found) { _, new in new }
            case .failure(let error): failure = ControlFailure(error.code)
            }
            missing.subtract(elements.keys)
        }
        var gained: [WindowID: WindowTraits] = [:]
        for id in request.wanted.subtracting(missing) {
            switch elements[id]!.traits() {
            case .success(let traits):
                gained[id] = traits
                watch(id)
            case .failure(let error):
                // Ask for the element again next time, because this one may be out of date. A busy app says
                // nothing about that, and it may not name the window again.
                if error.code != .cannotComplete { elements[id] = nil }
                missing.insert(id)
                failure = ControlFailure(error.code)
            }
        }
        report(.gainedControl(gained))
        if !missing.isEmpty { report(.failed(missing, failure)) }
    }

    private func readWindows() -> Result<[WindowID: AXUIElement], AccessibilityError> {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value)
        guard error == .success else { return .failure(AccessibilityError(code: error)) }
        var found: [WindowID: AXUIElement] = [:]
        for window in value as? [AXUIElement] ?? [] {
            do {
                found[try PrivateMacOS.windowNumber(of: window)] = window
            } catch {
                // The app stopped answering halfway. Report that instead of an incomplete answer.
                if error.code == .cannotComplete { return .failure(error) }
            }
        }
        return .success(found)
    }

    /// Apps that are still starting refuse this, so it is tried again with the next request.
    private func observeNewWindows() {
        guard observer == nil else { return }
        var new: AXObserver?
        let created = AXObserverCreate(
            app,
            { _, window, event, context in
                let connection = Unmanaged<AppConnection>.fromOpaque(context!).takeUnretainedValue()
                if event as String == kAXWindowCreatedNotification {
                    connection.windowOpened(window)
                } else {
                    connection.elementDestroyed(window)
                }
            }, &new)
        guard created == .success, let new else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let added = AXObserverAddNotification(new, element, kAXWindowCreatedNotification as CFString, context)
        guard added == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(new), .defaultMode)
        observer = new
    }

    private func windowOpened(_ window: AXUIElement) {
        // If this fails, the comparison with the window list finds the window.
        guard let id = try? PrivateMacOS.windowNumber(of: window) else { return }
        guard case .success(let traits) = window.traits() else { return }
        elements[id] = window
        watch(id)
        report(.gainedControl([id: traits]))
    }

    /// If this fails, it is tried again with the next request. Without it, the comparison with the window list finds out
    /// that the window is gone.
    private func watch(_ id: WindowID) {
        guard let observer, let window = elements[id], watched[id].map({ CFEqual($0, window) }) != true else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let added = AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString, context)
        if added == .success || added == .notificationAlreadyRegistered { watched[id] = window }
    }

    private func elementDestroyed(_ element: AXUIElement) {
        guard let id = watched.first(where: { CFEqual($0.value, element) })?.key else { return }
        watched[id] = nil
        // An app can replace the element of a window that stays open. Then it still names the window.
        guard case .success(let found) = readWindows() else { return }
        if let new = found[id] {
            elements[id] = new
            return watch(id)
        }
        report(.closing(id))
    }
}

extension ControlFailure {
    init(_ error: AXError) {
        self =
            switch error {
            case .cannotComplete: .timedOut
            case .apiDisabled: .refused
            default: .other(code: error.rawValue)
            }
    }
}
