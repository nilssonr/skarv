/// Keys that are pressed together, such as `lctrl+alt+h`.
public struct Shortcut: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        /// The key that types this character in the current keyboard layout.
        case character(Character)
        case named(NamedKey)
    }

    public enum NamedKey: String, CaseIterable, Sendable {
        case `return`, space, tab, escape, delete, left, right, up, down, home, end, pageup, pagedown
        case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12, f13, f14, f15, f16, f17, f18, f19, f20

        var isFunctionKey: Bool { rawValue.first == "f" }
    }

    public enum Modifier: String, CaseIterable, Sendable {
        case cmd, alt, ctrl, shift
    }

    /// Which ctrl key must be down, if the shortcut has ctrl.
    public enum ControlSide: Sendable {
        case either, left, right
    }

    public var key: Key
    public var modifiers: Set<Modifier>
    public var controlSide = ControlSide.either

    public init(key: Key, modifiers: Set<Modifier>, controlSide: ControlSide = .either) {
        self.key = key
        self.modifiers = modifiers
        self.controlSide = controlSide
    }

    public struct Mistake: Error, Equatable {
        public var message: String
    }

    public init(_ text: String) throws(Mistake) {
        var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { part in
            String(part.drop { $0 == " " }.reversed().drop { $0 == " " }.reversed())
        }
        // In alt++ the last plus is the key.
        if parts.count > 1, parts.suffix(2) == ["", ""] { parts.replaceSubrange((parts.count - 2)..., with: ["+"]) }
        var modifiers: Set<Modifier> = []
        var side = ControlSide.either
        for part in parts.dropLast() {
            let modifier: Modifier
            switch part {
            case "lctrl": (modifier, side) = (.ctrl, .left)
            case "rctrl": (modifier, side) = (.ctrl, .right)
            default:
                guard let known = Modifier(rawValue: part) else {
                    throw Mistake(message: "\"\(part)\" isn't a modifier. Use cmd, alt, ctrl, lctrl, rctrl or shift")
                }
                modifier = known
            }
            guard modifiers.insert(modifier).inserted else { throw Mistake(message: "\(modifier) is there twice") }
        }

        let name = parts.last ?? ""
        if let named = NamedKey(rawValue: name) {
            key = .named(named)
        } else if name.count == 1, let character = name.first {
            key = .character(character)
        } else if name.isEmpty || Modifier(rawValue: name) != nil || name == "lctrl" || name == "rctrl" {
            throw Mistake(message: "it must end with a key, such as alt+h")
        } else {
            let names = NamedKey.allCases.filter { !$0.isFunctionKey }.map(\.rawValue).joined(separator: ", ")
            throw Mistake(message: "\"\(name)\" isn't a key. Use one character, f1 to f20, or \(names)")
        }
        self.modifiers = modifiers
        controlSide = side

        if case .named(let named) = key, named.isFunctionKey { return }
        // Shift alone would take a capital letter away from every app.
        guard !modifiers.isDisjoint(with: [.cmd, .alt, .ctrl]) else {
            throw Mistake(message: "it needs cmd, alt or ctrl, because the key would no longer work for typing")
        }
    }

    /// macOS doesn't tell left ctrl from right ctrl when it registers a shortcut, so these share one.
    public var withoutSide: Shortcut {
        Shortcut(key: key, modifiers: modifiers)
    }

    /// True if one press could mean both shortcuts.
    public func conflicts(with other: Shortcut) -> Bool {
        withoutSide == other.withoutSide
            && (controlSide == other.controlSide || controlSide == .either || other.controlSide == .either)
    }
}

/// Something a shortcut does.
public enum Action: Equatable, Sendable {
    /// Brings an app to the front, or starts it. `new` starts another copy even if it is running.
    case open(app: String, new: Bool)
    case focus(Direction)
    /// Moves the window beside its neighbor in this direction.
    case warp(Direction)

    /// Reads actions that are written as words, such as `focus west`.
    init?(words text: String) {
        let words = text.split(separator: " ")
        guard words.count == 2, let direction = Direction(rawValue: String(words[1])) else { return nil }
        switch words[0] {
        case "focus": self = .focus(direction)
        case "warp": self = .warp(direction)
        default: return nil
        }
    }

    static let examples = "\"focus west\", \"warp west\" (or south, north, east) or { open = \"Terminal\" }"
}

/// One line under `[shortcuts]`.
public struct Binding: Equatable, Sendable {
    /// As it is written in the file.
    public var text: String
    public var line: Int
    public var shortcut: Shortcut
    public var action: Action
}
