import AppKit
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

/// Reports fn + drag, and the double press that opens the cheat sheet, while skarv has permission.
@MainActor
final class Mouse {
    private let movable: MovableWindows
    private let handle: @MainActor (MouseFilter.Event) -> Void
    /// Nil turns the double press off.
    var sheetKey: SheetKey? { didSet { tap?.sheetKey = sheetKey } }
    var onDoublePress: @MainActor () -> Void = {}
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
        } onDoublePress: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // While a password field has the keyboard, macOS may hide the keys between the presses.
                    if !Shortcuts.isSecureInputOn { self?.onDoublePress() }
                }
            }
        }
        tap.sheetKey = sheetKey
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

/// Sees every click and modifier key before the apps do, on its own thread, so that work on the main thread never delays one.
private final class MouseTap: Thread, @unchecked Sendable {
    private struct Shared {
        var isStopped = false
        var hasFailed = false
        /// Newer points replace one that wasn't used yet.
        var point: Point?
        var sheetKey: SheetKey?
    }

    private let movable: MovableWindows
    private let report: @Sendable (MouseFilter.Event) -> Void
    private let onDoublePress: @Sendable () -> Void
    private let shared = Mutex(Shared())

    // Used only on this thread.
    private var port: CFMachPort?
    /// Only on during a drag, until the Escape that cancelled it comes up, and from a press of the key for the cheat sheet until
    /// the next key. skarv sees no other keys.
    private var keyPort: CFMachPort?
    private var isDragging = false
    /// Escape cancelled a drag and is still down. The app must not see it repeat.
    private var isEscapeTaken = false
    private var filter = MouseFilter()
    private var doublePress = DoublePress()
    private var last = Point(x: 0, y: 0)

    init(
        movable: MovableWindows, report: @escaping @Sendable (MouseFilter.Event) -> Void, onDoublePress: @escaping @Sendable () -> Void
    ) {
        self.movable = movable
        self.report = report
        self.onDoublePress = onDoublePress
        super.init()
        name = "mouse"
        qualityOfService = .userInteractive
    }

    var hasFailed: Bool { shared.withLock { $0.hasFailed } }

    var sheetKey: SheetKey? {
        get { shared.withLock { $0.sheetKey } }
        set { shared.withLock { $0.sheetKey = newValue } }
    }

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
            .otherMouseDown, .flagsChanged,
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
        if failed, !hadFailed { SkarvApp.log.error("macOS doesn't let skarv see mouse clicks, so fn + drag and the cheat sheet don't work") }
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
            doublePress.cancel()
            return false
        }
        if type == .keyDown { cancelDoublePress() }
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
        if type == .flagsChanged {
            modifiersChanged(event.flags)
            return false
        }
        cancelDoublePress()
        if type == .otherMouseDown { return false }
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

    private func modifiersChanged(_ flags: CGEventFlags) {
        guard let key = sheetKey else { return cancelDoublePress() }
        let wasWaiting = doublePress.isWaiting
        // The click of a drag that is going on came before the first press.
        let others = flags.contains(.maskSecondaryFn) || NSEvent.pressedMouseButtons != 0
        let isDouble = doublePress.changed(
            key, held: SheetKey.held(in: flags.rawValue), others: others, at: ProcessInfo.processInfo.systemUptime)
        if doublePress.isWaiting != wasWaiting { switchKeyPort() }
        if isDouble { onDoublePress() }
    }

    private func cancelDoublePress() {
        guard doublePress.isWaiting else { return }
        doublePress.cancel()
        switchKeyPort()
    }

    private func switchKeyPort() {
        CGEvent.tapEnable(tap: keyPort!, enable: isDragging || isEscapeTaken || doublePress.isWaiting)
    }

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

extension SheetKey {
    /// The low bits tell which modifier keys are down. Apple doesn't document them, but they are in IOKit's IOLLEvent.h, such as
    /// NX_DEVICELSHIFTKEYMASK.
    private var bit: UInt64 {
        switch self {
        case .lctrl: 0x1
        case .lshift: 0x2
        case .rshift: 0x4
        case .lcmd: 0x8
        case .rcmd: 0x10
        case .lalt: 0x20
        case .ralt: 0x40
        case .rctrl: 0x2000
        }
    }

    fileprivate static func held(in flags: UInt64) -> Set<SheetKey> {
        Set(allCases.filter { flags & $0.bit != 0 })
    }
}
