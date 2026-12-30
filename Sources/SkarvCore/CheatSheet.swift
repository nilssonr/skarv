/// All shortcuts in groups, with names for people.
public struct CheatSheet: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var name: String
        public var keys: String
    }

    public struct Group: Equatable, Sendable {
        public var title: String
        public var rows: [Row]
    }

    public var groups: [Group]

    /// `appName` gives the name of an app for what the config has, which can be a bundle identifier.
    public init(_ bindings: [Binding], appName: (String) -> String) {
        groups = Self.titles.compactMap { title in
            let rows = bindings.filter { $0.action.group == title }.map {
                Row(name: $0.action.name(appName: appName), keys: $0.shortcut.symbols)
            }
            return rows.isEmpty ? nil : Group(title: title, rows: rows)
        }
    }

    private static let titles = ["Focus", "Move", "Resize", "Window", "Desktops", "Apps"]

    /// Spreads the groups over columns of at most `lines` lines, about equally long. A title takes one line, and so does the space
    /// between two groups. A group is only split if it is longer than a column. The rest of it has no title.
    public func columns(lines: Int) -> [[Group]] {
        let most = max(lines, 2)
        let count = max(flow(most).count, min(3, groups.count))
        for height in 2..<most {
            let columns = flow(height)
            if columns.count <= count { return columns }
        }
        return flow(most)
    }

    private func flow(_ height: Int) -> [[Group]] {
        var columns: [[Group]] = []
        var free = 0
        for group in groups {
            if group.rows.count + 2 <= free {
                columns[columns.count - 1].append(group)
                free -= group.rows.count + 2
                continue
            }
            var rows = group.rows[...]
            while !rows.isEmpty {
                let part = rows.prefix(height - 1)
                columns.append([Group(title: rows.startIndex == 0 ? group.title : "", rows: Array(part))])
                rows = rows.dropFirst(part.count)
                free = height - 1 - part.count
            }
        }
        return columns
    }
}

extension Action {
    fileprivate var group: String {
        switch self {
        case .focus, .navigate: "Focus"
        case .warp: "Move"
        case .resize: "Resize"
        case .balance, .toggle: "Window"
        case .move: "Desktops"
        case .open: "Apps"
        }
    }

    fileprivate func name(appName: (String) -> String) -> String {
        switch self {
        case .focus(let direction): "Focus \(direction.side)"
        case .navigate(let direction): "Pane or window \(direction.side)"
        case .warp(let direction): "Move \(direction.side)"
        case .resize(let direction, let points): "Resize \(direction.side) by \(Int(points))"
        case .balance: "Same size for all"
        case .toggle(.float): "Float"
        case .toggle(.zoom): "Zoom"
        case .toggle(.fullscreen): "Full screen"
        case .move(let desktop): "Send to desktop \(desktop)"
        case .open(let app, let new): new ? "New \(appName(app))" : appName(app)
        }
    }
}

extension Direction {
    fileprivate var side: String {
        switch self {
        case .west: "left"
        case .south: "down"
        case .north: "up"
        case .east: "right"
        }
    }
}

extension Shortcut {
    /// As in the menus of macOS, such as `⌥⇧H`.
    public var symbols: String {
        let control =
            switch controlSide {
            case .either: "⌃"
            case .left: "left ⌃"
            case .right: "right ⌃"
            }
        let order: [(Modifier, String)] = [(.ctrl, control), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        return order.filter { modifiers.contains($0.0) }.map(\.1).joined() + key.symbol
    }
}

extension Shortcut.Key {
    fileprivate var symbol: String {
        switch self {
        // ß would become SS.
        case .character(let character): character.uppercased().count == 1 ? character.uppercased() : String(character)
        case .named(.return): "↩"
        case .named(.space): "Space"
        case .named(.tab): "⇥"
        case .named(.escape): "⎋"
        case .named(.delete): "⌫"
        case .named(.left): "←"
        case .named(.right): "→"
        case .named(.up): "↑"
        case .named(.down): "↓"
        case .named(.home): "Home"
        case .named(.end): "End"
        case .named(.pageup): "Page Up"
        case .named(.pagedown): "Page Down"
        case .named(let key): key.rawValue.uppercased()
        }
    }
}
