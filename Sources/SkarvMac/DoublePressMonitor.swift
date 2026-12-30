import AppKit
import SkarvCore

/// Notices when the key for the cheat sheet is pressed twice. macOS only tells skarv about modifier keys here. Other keys and
/// clicks are counted by macOS, and skarv never learns which they were.
@MainActor
final class DoublePressMonitor {
    private let onDoublePress: () -> Void
    private var key: SheetKey?
    private var isAllowed = false
    private var monitor: Any?
    private var filter = DoublePress()

    init(_ key: SheetKey?, onDoublePress: @escaping () -> Void) {
        self.key = key
        self.onDoublePress = onDoublePress
    }

    func use(_ new: SheetKey?) {
        guard new != key else { return }
        key = new
        update()
    }

    /// macOS reports keys only to a monitor that was added while skarv had permission.
    func allow(_ allowed: Bool) {
        isAllowed = allowed
        update()
    }

    private func update() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        filter = DoublePress()
        guard isAllowed, let key else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let (flags, time) = (event.modifierFlags.rawValue, event.timestamp)
            MainActor.assumeIsolated { self?.changed(key, flags, time) }
        }
        if monitor == nil { SkarvApp.log.error("macOS doesn't let skarv see modifier keys, so the cheat sheet can't be opened") }
    }

    private func changed(_ key: SheetKey, _ flags: UInt, _ time: TimeInterval) {
        // A drag that began before the first press isn't in `inputs`.
        var others = flags & NSEvent.ModifierFlags.function.rawValue != 0 || NSEvent.pressedMouseButtons != 0
        // When the main thread is late, `inputs` already has keys and clicks that came after this event.
        if Self.lastInput > time { others = true }
        let isDouble = filter.changed(key, held: SheetKey.held(in: flags), others: others, at: time, inputs: Self.inputs)
        if isDouble { onDoublePress() }
    }

    private static let inputTypes: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]

    private static var inputs: UInt64 {
        inputTypes.reduce(0) { $0 + UInt64(CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)) }
    }

    /// When the last key press or click was, on the clock that events use.
    private static var lastInput: TimeInterval {
        let ago = inputTypes.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min()!
        return ProcessInfo.processInfo.systemUptime - ago
    }
}

extension SheetKey {
    /// The low bits tell which modifier keys are down. Apple doesn't document them, but they are in IOKit's IOLLEvent.h, such as
    /// NX_DEVICELSHIFTKEYMASK.
    private var bit: UInt {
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

    static func held(in flags: UInt) -> Set<SheetKey> {
        Set(allCases.filter { flags & $0.bit != 0 })
    }
}
