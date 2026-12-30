/// Everything the user can set.
public struct Config: Equatable, Sendable {
    /// Points between windows.
    public var gap = 4.0
    /// Points at the edges of the screen.
    public var padding = 4.0
    public var floating = FloatingApps()

    public init() {}

    public init(toml text: String) throws(ConfigError) {
        let root = try TOML.parse(text)
        try root.allowOnly(["layout", "float"], in: "the file")
        if let layout = try root.table("layout") {
            try layout.allowOnly(["gap", "padding"], in: "[layout]")
            gap = try layout.points("gap") ?? gap
            padding = try layout.points("padding") ?? padding
        }
        for rule in try root.tables("float") {
            try rule.allowOnly(["app"], in: "[[float]]")
            guard let app = try rule.string("app") else {
                throw ConfigError(line: rule.line, "[[float]] needs \"app\", with a name or bundle identifier")
            }
            floating.apps.insert(app)
        }
    }
}

extension TOML.Table {
    /// Names every setting that exists, so that a typing mistake is easy to correct.
    fileprivate func allowOnly(_ allowed: [String], in place: String) throws(ConfigError) {
        for key in keys where !allowed.contains(key) {
            throw ConfigError(
                line: self[key]!.line, "unknown setting \"\(key)\" in \(place). Expected \(allowed.joined(separator: " or "))")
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

    fileprivate func points(_ key: String) throws(ConfigError) -> Double? {
        guard let entry = self[key] else { return nil }
        let points: Double? =
            switch entry.value {
            case .integer(let integer): Double(integer)
            case .decimal(let decimal): decimal
            default: nil
            }
        guard let points, (0...200).contains(points) else {
            throw ConfigError(line: entry.line, "\"\(key)\" must be a number from 0 to 200")
        }
        return points
    }
}
