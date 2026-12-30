import AppKit
import Carbon.HIToolbox
import SkarvCore

/// Registers the shortcuts with macOS. It only tells skarv about these, not about other keys.
@MainActor
final class Shortcuts {
    /// Shortcuts that don't work, with the reason.
    private(set) var problems: [String] = []
    /// Called after the shortcuts were registered, also when the keyboard layout changed.
    var onRegister: () -> Void = {}
    private var bindings: [Binding]
    private let perform: (Action) -> Void
    private var repeating: (id: UInt32, timer: Timer)?
    /// Never used twice, because a press can still be on its way when the shortcuts change.
    private var lastID: UInt32 = 0
    private var registered: [UInt32: (reference: EventHotKeyRef, code: UInt32, bindings: [Binding])] = [:]
    /// Without an action it is only kept until the key comes up.
    private var escape: (id: UInt32, reference: EventHotKeyRef, action: (() -> Void)?)?
    private var isEscapeDown = false

    /// While a password field has the keyboard, macOS may hold back shortcuts.
    static var isSecureInputOn: Bool { IsSecureEventInputEnabled() }

    init(_ bindings: [Binding], perform: @escaping (Action) -> Void) {
        self.bindings = bindings
        self.perform = perform
    }

    func start() {
        installHandler()
        register()
        // Another layout can have the characters on other keys. AppKit can hold these notifications back once
        // the app stops being active, for example after a click in the permission window.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(register),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    func use(_ new: [Binding]) {
        guard new != bindings else { return }
        bindings = new
        register()
    }

    /// Takes Escape away from the apps until this is called with nil. If Escape is down then, the app in front must not see it
    /// repeat, so it is only given back when it comes up.
    func onEscape(_ action: (() -> Void)?) {
        if action == nil, isEscapeDown {
            escape?.action = nil
            return
        }
        releaseEscape()
        guard let action else { return }
        lastID += 1
        var reference: EventHotKeyRef?
        let error = RegisterEventHotKey(
            UInt32(kVK_Escape), 0, EventHotKeyID(signature: Self.signature, id: lastID), GetEventDispatcherTarget(), 0, &reference)
        guard error == noErr, let reference else {
            SkarvApp.log.error("macOS refused Escape for the cheat sheet (error \(error))")
            return
        }
        escape = (lastID, reference, action)
    }

    private func releaseEscape() {
        if let escape { UnregisterEventHotKey(escape.reference) }
        escape = nil
        isEscapeDown = false
    }

    @objc private func register() {
        stopRepeating()
        for (reference, _, _) in registered.values { UnregisterEventHotKey(reference) }
        registered = [:]
        problems = []
        let layout = KeyboardLayout()
        // The same keys with left and with right ctrl are one shortcut to macOS.
        let groups = Dictionary(grouping: bindings, by: \.shortcut.withoutSide).values.sorted { $0[0].line < $1[0].line }
        for group in groups {
            let shortcut = group[0].shortcut
            let names = group.map { "\"\($0.text)\"" }.joined(separator: " and ")
            guard let code = layout.code(for: shortcut.key, withCmd: shortcut.modifiers.contains(.cmd)) else {
                problems.append(
                    "The keyboard layout has no key for the shortcut \(names). Choose another key in the config. The other shortcuts work.")
                continue
            }
            lastID += 1
            let id = lastID
            var reference: EventHotKeyRef?
            let error = RegisterEventHotKey(
                code, shortcut.modifiers.carbonFlags, EventHotKeyID(signature: Self.signature, id: id),
                GetEventDispatcherTarget(), 0, &reference)
            guard error == noErr, let reference else {
                problems.append(
                    "macOS refused the shortcut \(names) (error \(error)). Choose other keys in the config. The other shortcuts work.")
                continue
            }
            registered[id] = (reference, code, group)
        }
        onRegister()
    }

    private static let signature: OSType = 0x736B_7276  // "skrv"

    private func installHandler() {
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context in
                var id = EventHotKeyID()
                let error = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard error == noErr, id.signature == 0x736B_7276, let context else { return OSStatus(eventNotHandledErr) }
                let number = id.id
                var modifiers = UInt32(0)
                GetEventParameter(
                    event, EventParamName(kEventParamKeyModifiers), EventParamType(typeUInt32), nil, MemoryLayout<UInt32>.size,
                    nil, &modifiers)
                let eventModifiers = modifiers
                let isPressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated {
                    if isPressed { shortcuts.pressed(number, eventModifiers) } else { shortcuts.released(number) }
                }
                return noErr
            }, kinds.count, kinds, Unmanaged.passRetained(self).toOpaque(), nil)
    }

    private func pressed(_ id: UInt32, _ eventModifiers: UInt32) {
        stopRepeating()
        if let escape, escape.id == id {
            isEscapeDown = true
            escape.action?()
            return
        }
        guard let (_, code, bindings) = registered[id] else { return }
        let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
        SkarvApp.log.debug("Keys down: \(String(flags, radix: 16), privacy: .public), event: \(String(eventModifiers, radix: 16), privacy: .public)")
        guard let binding = Self.choose(from: bindings, flags: flags) else {
            // The other ctrl key is down, or ctrl was already released.
            SkarvApp.log.info("\(bindings[0].text, privacy: .public) was pressed without the ctrl key it needs")
            if flags & CGEventFlags.maskControl.rawValue != 0 { passOn(code, bindings[0].shortcut, flags) }
            return
        }
        if case .navigate = binding.action, let app = Self.keyboardApp,
            !Tmux.clients(below: app).isEmpty
        {
            // tmux runs `skarv navigate` when it has no pane left in this direction.
            return passOn(code, binding.shortcut, flags)
        }
        SkarvApp.log.debug("Shortcut \(binding.text, privacy: .public)")
        perform(binding.action)
        // Without a modifier there is no way to notice that a release was missed, and it would never stop.
        if binding.action.repeats, !binding.shortcut.modifiers.isEmpty { startRepeating(binding, id) }
    }

    /// The app that gets what the user types. A panel such as Spotlight can have the keyboard while another app is in front.
    private static var keyboardApp: AppID? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &value)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            SkarvApp.log.info("macOS didn't say which app has the keyboard (error \(error.rawValue)), so it is the one in front")
            return NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        var app: pid_t = 0
        return AXUIElementGetPid(value as! AXUIElement, &app) == .success ? app : nil
    }

    /// Gives a key to the app that has the keyboard. macOS doesn't take it as a shortcut again, because it goes straight to the app.
    private func passOn(_ code: UInt32, _ shortcut: Shortcut, _ flags: UInt64) {
        guard let app = Self.keyboardApp else { return }
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: isDown) else { return }
            // The low bits of `flags` tell the app which ctrl key it was.
            event.flags = CGEventFlags(rawValue: flags).union(shortcut.modifiers.eventFlags)
            event.postToPid(app)
        }
    }

    /// The next shortcut can be pressed before the keys of the one before are up.
    private func released(_ id: UInt32) {
        if repeating?.id == id { stopRepeating() }
        if let escape, escape.id == id {
            isEscapeDown = false
            if escape.action == nil { releaseEscape() }
        }
    }

    /// macOS repeats a key that is held for typing, but not a shortcut. This uses the user's speed for typing.
    private func startRepeating(_ binding: Binding, _ id: UInt32) {
        let timer = Timer(
            fire: Date(timeIntervalSinceNow: NSEvent.keyRepeatDelay), interval: max(NSEvent.keyRepeatInterval, 0.03), repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // In case macOS doesn't say that the keys were released, for example when the screen locks.
                let flags = CGEventSource.flagsState(.combinedSessionState)
                guard flags.isSuperset(of: binding.shortcut.modifiers.eventFlags),
                    Self.choose(from: [binding], flags: flags.rawValue) != nil
                else { return self.stopRepeating() }
                self.perform(binding.action)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeating = (id, timer)
    }

    private func stopRepeating() {
        repeating?.timer.invalidate()
        repeating = nil
    }

    /// The low bits tell which ctrl key is down. Apple doesn't document them, but they are in IOKit's
    /// IOLLEvent.h as NX_DEVICELCTLKEYMASK and NX_DEVICERCTLKEYMASK.
    static func choose(from bindings: [Binding], flags: UInt64) -> Binding? {
        bindings.first { binding in
            switch binding.shortcut.controlSide {
            case .either: true
            case .left: flags & 0x1 != 0
            case .right: flags & 0x2000 != 0
            }
        }
    }
}

extension Set<Shortcut.Modifier> {
    fileprivate var eventFlags: CGEventFlags {
        reduce(into: []) { flags, modifier in
            switch modifier {
            case .cmd: flags.insert(.maskCommand)
            case .alt: flags.insert(.maskAlternate)
            case .ctrl: flags.insert(.maskControl)
            case .shift: flags.insert(.maskShift)
            }
        }
    }

    fileprivate var carbonFlags: UInt32 {
        reduce(0) { flags, modifier in
            switch modifier {
            case .cmd: flags | UInt32(cmdKey)
            case .alt: flags | UInt32(optionKey)
            case .ctrl: flags | UInt32(controlKey)
            case .shift: flags | UInt32(shiftKey)
            }
        }
    }
}
