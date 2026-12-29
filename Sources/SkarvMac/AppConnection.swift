import ApplicationServices
import SkarvCore
import Synchronization

/// Talks to one app through the Accessibility API, on its own thread, so that an app that hangs only holds
/// up itself. Accessibility elements never leave the thread. Only window numbers do.
final class AppConnection: Thread, @unchecked Sendable {
    enum Report: Sendable {
        case gainedControl(Set<WindowID>)
        case failed(Set<WindowID>, ControlFailure)
    }

    private struct Shared {
        /// Requests that wait for a busy app are merged into one, so that they don't build up a queue.
        var request: Request?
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
    private var source: CFRunLoopSource!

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
        context.perform = { Unmanaged<AppConnection>.fromOpaque($0!).takeUnretainedValue().handleRequest() }
        source = CFRunLoopSourceCreate(nil, 0, &context)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        shared.withLock { $0.runLoop = CFRunLoopGetCurrent() }

        handleRequest()
        while !shared.withLock({ $0.isStopped }) {
            CFRunLoopRunInMode(.defaultMode, .infinity, true)
        }
        shared.withLock { $0.runLoop = nil }
        CFRunLoopSourceInvalidate(source)
    }

    private func handleRequest() {
        guard let request = shared.withLock({ $0.request.take() }) else { return }
        observeNewWindows()
        elements = elements.filter { request.existing.contains($0.key) }

        var missing = request.wanted.subtracting(elements.keys)
        var failure = ControlFailure.notNamedByApp
        if !missing.isEmpty {
            switch readWindows() {
            case .success(let found): elements.merge(found) { _, new in new }
            case .failure(let error): failure = ControlFailure(error.code)
            }
            missing.subtract(elements.keys)
        }
        report(.gainedControl(request.wanted.subtracting(missing)))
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
            { _, window, _, context in
                Unmanaged<AppConnection>.fromOpaque(context!).takeUnretainedValue().windowOpened(window)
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
        elements[id] = window
        report(.gainedControl([id]))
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
