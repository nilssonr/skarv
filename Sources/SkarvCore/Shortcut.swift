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
    /// The same as `focus`, but in a terminal with tmux its panes come first.
    case navigate(Direction)
    /// Moves the window beside its neighbor in this direction.
    case warp(Direction)
    /// Moves an edge of the window this many points.
    case resize(Direction, by: Double)
    /// Gives all windows on the desktop the same space.
    case balance
    /// The second time puts the window back.
    case toggle(Toggle)
    /// Sends the window to another desktop of its display. The first is 1.
    case move(desktop: Int)

    public enum Toggle: String, Sendable {
        /// Out of the layout.
        case float
        /// As large as the desktop allows.
        case zoom
        /// The full screen of macOS, on a desktop of its own.
        case fullscreen
    }

    /// True if holding the shortcut does it again and again.
    public var repeats: Bool {
        if case .resize = self { true } else { false }
    }

    /// Reads actions that are written as words, such as `focus west`.
    init?(words text: String) {
        let words = text.split(separator: " ")
        if words == ["balance"] {
            self = .balance
            return
        }
        if words.count == 2, words[0] == "toggle", let toggle = Toggle(rawValue: String(words[1])) {
            self = .toggle(toggle)
            return
        }
        if words.count == 4, words[0...2] == ["move", "to", "desktop"] {
            guard let number = Int(words[3]), (1...16).contains(number) else { return nil }
            self = .move(desktop: number)
            return
        }
        guard words.count >= 2, let direction = Direction(rawValue: String(words[1])) else { return nil }
        switch (words[0], words.count) {
        case ("focus", 2): self = .focus(direction)
        case ("navigate", 2): self = .navigate(direction)
        case ("warp", 2): self = .warp(direction)
        case ("resize", 3):
            guard let points = Int(words[2]), (1...10_000).contains(points) else { return nil }
            self = .resize(direction, by: Double(points))
        default: return nil
        }
    }

    static let examples = "\"focus west\", \"navigate west\", \"warp west\", \"resize west 50\" (or south, north, east), \"balance\", \"toggle float\" (or zoom, fullscreen), \"move to desktop 2\" or { open = \"Terminal\" }"
}

/// One line under `[shortcuts]`.
public struct Binding: Equatable, Sendable {
    /// As it is written in the file.
    public var text: String
    public var line: Int
    public var shortcut: Shortcut
    public var action: Action

    public init(text: String, line: Int, shortcut: Shortcut, action: Action) {
        self.text = text
        self.line = line
        self.shortcut = shortcut
        self.action = action
    }
}
