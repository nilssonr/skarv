/// Everything the user can set.
public struct Config: Equatable, Sendable {
    /// Points between windows.
    public var gap = 4.0
    /// Points at the edges of the screen.
    public var padding = 4.0
    public var floating = FloatingApps()
    public var minimums = SizeRules()
    /// Marks the window that a dragged one will swap places with.
    public var dropColor = Color("#0a84ff")!
    public var border = BorderStyle()
    /// Pressed twice, it shows the cheat sheet. Nil turns that off.
    public var sheetKey: SheetKey? = .lshift
    public var shortcuts: [Binding] = []

    public init() {}

    public init(toml text: String) throws(ConfigError) {
        let root = try TOML.parse(text)
        try root.allowOnly(["layout", "border", "drop", "cheatsheet", "shortcuts", "float", "minimum"], in: "the file")
        if let layout = try root.table("layout") {
            try layout.allowOnly(["gap", "padding"], in: "[layout]")
            gap = try layout.points("gap") ?? gap
            padding = try layout.points("padding") ?? padding
        }
        if let table = try root.table("border") {
            try table.allowOnly(["width", "color", "radius"], in: "[border]")
            border.width = try table.points("width", upTo: 20) ?? border.width
            border.color = try table.color("color") ?? border.color
            border.radius = try table.points("radius", upTo: 100) ?? border.radius
        }
        if let drop = try root.table("drop") {
            try drop.allowOnly(["color"], in: "[drop]")
            dropColor = try drop.color("color") ?? dropColor
        }
        if let table = try root.table("cheatsheet") {
            try table.allowOnly(["key"], in: "[cheatsheet]")
            if let name = try table.string("key") {
                sheetKey = SheetKey(rawValue: name)
                guard sheetKey != nil || name == "none" else {
                    let names = SheetKey.allCases.map(\.rawValue).joined(separator: ", ")
                    throw ConfigError(line: table["key"]!.line, "\"key\" must be \(names) or none")
                }
            }
        }
        for rule in try root.tables("float") {
            try rule.allowOnly(["app"], in: "[[float]]")
            guard let app = try rule.string("app") else {
                throw ConfigError(line: rule.line, "[[float]] needs \"app\", with a name or bundle identifier")
            }
            floating.apps.insert(app)
        }
        for rule in try root.tables("minimum") {
            try rule.allowOnly(["app", "width", "height"], in: "[[minimum]]")
            guard let app = try rule.string("app") else {
                throw ConfigError(line: rule.line, "[[minimum]] needs \"app\", with a name or bundle identifier")
            }
            let (width, height) = (try rule.points("width", upTo: 10_000), try rule.points("height", upTo: 10_000))
            guard width != nil || height != nil else {
                throw ConfigError(line: rule.line, "[[minimum]] needs \"width\", \"height\" or both")
            }
            minimums.add(Size(width: width ?? 0, height: height ?? 0), for: app)
        }
        if let table = try root.table("shortcuts") { shortcuts = try table.bindings() }
    }
}

extension TOML.Table {
    fileprivate func bindings() throws(ConfigError) -> [Binding] {
        var bindings: [Binding] = []
        for text in keys {
            let entry = self[text]!
            let shortcut: Shortcut
            do {
                shortcut = try Shortcut(text)
            } catch {
                throw ConfigError(line: entry.line, "\"\(text)\" isn't a shortcut: \(error.message)")
            }
            if let earlier = bindings.first(where: { $0.shortcut.conflicts(with: shortcut) }) {
                throw ConfigError(line: entry.line, "\"\(text)\" is the same shortcut as \"\(earlier.text)\" on line \(earlier.line)")
            }
            bindings.append(Binding(text: text, line: entry.line, shortcut: shortcut, action: try entry.action(for: text)))
        }
        return bindings
    }

    /// Names every setting that exists, so that a typing mistake is easy to correct.
    fileprivate func allowOnly(_ allowed: [String], in place: String) throws(ConfigError) {
        let list = (allowed.count > 1 ? [allowed.dropLast().joined(separator: ", ")] : []) + allowed.suffix(1)
        for key in keys where !allowed.contains(key) {
            throw ConfigError(
                line: self[key]!.line, "unknown setting \"\(key)\" in \(place). Expected \(list.joined(separator: " or "))")
        }
    }

    fileprivate func table(_ key: String) throws(ConfigError) -> TOML.Table? {
        guard let entry = self[key] else { return nil }
        guard case .table(let table) = entry.value else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be a table, written as [\(key)]")
        }
        return table
    }

    fileprivate func tables(_ key: String) throws(ConfigError) -> [TOML.Table] {
        guard let entry = self[key] else { return [] }
        guard case .tables(let tables) = entry.value else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be written as [[\(key)]], once for every rule")
        }
        return tables
    }

    fileprivate func string(_ key: String) throws(ConfigError) -> String? {
        guard let entry = self[key] else { return nil }
        guard case .string(let string) = entry.value, !string.isEmpty else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be text in quotes")
        }
        return string
    }

    fileprivate func color(_ key: String) throws(ConfigError) -> Color? {
        guard let entry = self[key] else { return nil }
        guard case .string(let text) = entry.value, let color = Color(text) else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be a color such as \"#0a84ff\"")
        }
        return color
    }

    fileprivate func boolean(_ key: String) throws(ConfigError) -> Bool? {
        guard let entry = self[key] else { return nil }
        guard case .boolean(let boolean) = entry.value else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be true or false")
        }
        return boolean
    }

    fileprivate func points(_ key: String, upTo maximum: Int = 200) throws(ConfigError) -> Double? {
        guard let entry = self[key] else { return nil }
        let points: Double? =
            switch entry.value {
            case .integer(let integer): Double(integer)
            case .decimal(let decimal): decimal
            default: nil
            }
        guard let points, (0...Double(maximum)).contains(points) else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be a number from 0 to \(maximum)")
        }
        return points
    }
}

extension TOML.Entry {
    fileprivate func action(for shortcut: String) throws(ConfigError) -> Action {
        if case .string(let words) = value, let action = Action(words: words) { return action }
        if case .string(let text) = value {
            let words = text.split(separator: " ")
            if words.count > 1, ["focus", "navigate", "warp", "resize"].contains(words[0]), Direction(rawValue: String(words[1])) == nil {
                throw ConfigError(
                    line: line, "\"\(text)\" for \"\(shortcut)\": \"\(words[1])\" isn't a direction. Use west, south, north or east")
            }
        }
        guard case .table(let table) = value else {
            throw ConfigError(line: line, "\"\(shortcut)\" needs an action: \(Action.examples)")
        }
        try table.allowOnly(["open", "new"], in: "\"\(shortcut)\"")
        guard let app = try table.string("open") else {
            throw ConfigError(line: line, "\"\(shortcut)\" needs \"open\", with a name or bundle identifier")
        }
        return .open(app: app, new: try table.boolean("new") ?? false)
    }
}
