import CoreGraphics
import Foundation
import SkarvCore
import Synchronization

/// The windows that fn + drag works on, as of the last update.
final class MovableWindows: Sendable {
    private let stored = Mutex<Set<WindowID>>([])

    var windows: Set<WindowID> {
        get { stored.withLock { $0 } }
        set { stored.withLock { $0 = newValue } }
    }
}

/// Reports fn + drag while skarv has permission.
@MainActor
final class Mouse {
    private let movable: MovableWindows
    private let handle: @MainActor (MouseFilter.Event) -> Void
    private var tap: MouseTap?
    /// The last point of the drag that is going on.
    private var last: Point?

    init(movable: MovableWindows, handle: @escaping @MainActor (MouseFilter.Event) -> Void) {
        self.movable = movable
        self.handle = handle
    }

    var hasFailed: Bool { tap?.hasFailed == true }

    func start() {
        guard tap == nil else { return }
        let tap = MouseTap(movable: movable) { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.received(event) } }
        }
        self.tap = tap
        tap.start()
    }

    func stop() {
        tap?.stop()
        tap = nil
        if let last { received(.ended(last)) }
    }

    private func received(_ event: MouseFilter.Event) {
        switch event {
        case .began(_, _, let point):
            last = point
        case .moved:
            guard last != nil, let point = tap?.takePoint() else { return }
            last = point
            return handle(.moved(point))
        case .ended, .cancelled:
            last = nil
        }
        handle(event)
    }
}

/// Sees every click before the apps do, on its own thread, so that work on the main thread never delays a click.
private final class MouseTap: Thread, @unchecked Sendable {
    private struct Shared {
        var isStopped = false
        var hasFailed = false
        /// Newer points replace one that wasn't used yet.
        var point: Point?
    }

    private let movable: MovableWindows
    private let report: @Sendable (MouseFilter.Event) -> Void
    private let shared = Mutex(Shared())

    // Used only on this thread.
    private var port: CFMachPort?
    /// Only on during a drag, and until the Escape that cancelled it comes up, so that skarv sees no other keys.
    private var keyPort: CFMachPort?
    private var isDragging = false
    /// Escape cancelled a drag and is still down. The app must not see it repeat.
    private var isEscapeTaken = false
    private var filter = MouseFilter()
    private var last = Point(x: 0, y: 0)

    init(movable: MovableWindows, report: @escaping @Sendable (MouseFilter.Event) -> Void) {
        self.movable = movable
        self.report = report
        super.init()
        name = "mouse"
        qualityOfService = .userInteractive
    }

    var hasFailed: Bool { shared.withLock { $0.hasFailed } }

    func stop() { shared.withLock { $0.isStopped = true } }

    /// The newest point of the drag, or nil if it was used already.
    func takePoint() -> Point? { shared.withLock { $0.point.take() } }

    override func main() {
        while !shared.withLock({ $0.isStopped }) {
            connect()
            if port == nil { Thread.sleep(forTimeInterval: 1) } else { CFRunLoopRunInMode(.defaultMode, 1, false) }
        }
        if let port { CFMachPortInvalidate(port) }
        if let keyPort { CFMachPortInvalidate(keyPort) }
    }

    /// Runs once a second. macOS turns the tap off when it takes too long, or when the permission is removed.
    private func connect() {
        if let port, CGEvent.tapIsEnabled(tap: port) { return }
        // Without permission the tap stays off. An active one could hold up all clicks.
        guard Permission.current == .full else { return }
        if let port { return CGEvent.tapEnable(tap: port, enable: true) }
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged, .rightMouseUp,
        ]
        port = makePort(for: types) { _, type, event, context in
            let tap = Unmanaged<MouseTap>.fromOpaque(context!).takeUnretainedValue()
            return tap.takes(event, type) ? nil : Unmanaged.passUnretained(event)
        }
        keyPort = makePort(for: [.keyDown, .keyUp]) { _, type, event, context in
            let tap = Unmanaged<MouseTap>.fromOpaque(context!).takeUnretainedValue()
            return tap.takesKey(event, type) ? nil : Unmanaged.passUnretained(event)
        }
        if let keyPort { CGEvent.tapEnable(tap: keyPort, enable: false) }
        if port == nil || keyPort == nil {
            // Both or none, so that the next attempt starts over.
            for port in [port, keyPort].compactMap(\.self) { CFMachPortInvalidate(port) }
            (port, keyPort) = (nil, nil)
        }
        let failed = port == nil
        let hadFailed = shared.withLock { shared in
            defer { shared.hasFailed = failed }
            return shared.hasFailed
        }
        if failed, !hadFailed { SkarvApp.log.error("macOS doesn't let skarv see mouse clicks, so fn + drag doesn't work") }
    }

    private func makePort(for types: [CGEventType], callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) }, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let port { CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .defaultMode) }
        return port
    }

    /// Escape cancels the drag. If macOS turned this tap off, the next drag turns it on again.
    private func takesKey(_ event: CGEvent, _ type: CGEventType) -> Bool {
        guard type == .keyDown || type == .keyUp else {
            isEscapeTaken = false
            return false
        }
        guard event.getIntegerValueField(.keyboardEventKeycode) == 53 else { return false }
        if type == .keyDown, filter.cancel() {
            isEscapeTaken = true
            send(.cancelled, last)
            return true
        }
        guard isEscapeTaken else { return false }
        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
        // It came up, or it is pressed again because macOS sent its release elsewhere. That press is for the app.
        isEscapeTaken = false
        switchKeyPort()
        return type == .keyUp
    }

    private func takes(_ event: CGEvent, _ type: CGEventType) -> Bool {
        let point = Point(x: event.location.x, y: event.location.y)
        let result: (isTaken: Bool, event: MouseFilter.Event?)
        switch type {
        case .leftMouseDown, .rightMouseDown:
            let button = type == .leftMouseDown ? MouseButton.left : .right
            let action = MouseAction(
                button, fn: event.flags.contains(.maskSecondaryFn), shift: event.flags.contains(.maskShift),
                others: !event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]))
            result = filter.pressed(button, at: point, action: action) {
                PrivateMacOS.window(at: event.location).flatMap { movable.windows.contains($0) ? $0 : nil }
            }
        case .leftMouseDragged, .rightMouseDragged:
            result = filter.dragged(type == .leftMouseDragged ? .left : .right, to: point)
        case .leftMouseUp, .rightMouseUp:
            result = filter.released(type == .leftMouseUp ? .left : .right, at: point)
        default:
            // The tap was turned off. `connect` turns it on again if skarv still has permission.
            SkarvApp.log.notice("macOS turned off the mouse tap (\(type.rawValue))")
            // Permission may be gone, and then the key tap must not stay on for an Escape that is still down.
            isEscapeTaken = false
            if filter.reset() { send(.ended(last), last) } else { switchKeyPort() }
            connect()
            return false
        }
        if let event = result.event { send(event, point) }
        return result.isTaken
    }

    private func switchKeyPort() { CGEvent.tapEnable(tap: keyPort!, enable: isDragging || isEscapeTaken) }

    private func send(_ event: MouseFilter.Event, _ point: Point) {
        last = point
        switch event {
        case .began: isDragging = true
        case .ended, .cancelled: isDragging = false
        case .moved: break
        }
        if case .moved = event {} else { switchKeyPort() }
        guard case .moved = event else { return report(event) }
        // The main thread can be slower than the mouse. It then skips points instead of falling behind.
        let isWaiting = shared.withLock { shared in
            defer { shared.point = point }
            return shared.point != nil
        }
        if !isWaiting { report(event) }
    }
}
