/// A mistake in the config file.
public struct ConfigError: Error, Equatable, Sendable, CustomStringConvertible {
    public var line: Int
    public var message: String

    public init(line: Int, _ message: String) {
        self.line = line
        self.message = message
    }

    public var description: String { "line \(line): \(message)" }
}

/// The parts of TOML 1.0 that skarv needs. Everything else is an error that names the line, so that nothing in
/// the file is ever ignored.
public enum TOML {
    public indirect enum Value: Equatable, Sendable {
        case string(String)
        case integer(Int)
        case decimal(Double)
        case boolean(Bool)
        case array([Entry])
        case table(Table)
        /// Written as `[[name]]`, once for every table.
        case tables([Table])
    }

    public struct Entry: Equatable, Sendable {
        public var value: Value
        public var line: Int
    }

    public struct Table: Equatable, Sendable {
        public var line: Int
        /// In the order of the file.
        public private(set) var keys: [String] = []
        private var entries: [String: Entry] = [:]

        init(line: Int) {
            self.line = line
        }

        public subscript(key: String) -> Entry? { entries[key] }

        mutating func add(_ key: String, _ entry: Entry) throws(ConfigError) {
            if let earlier = entries[key] {
                throw ConfigError(line: entry.line, "\"\(key)\" is already set on line \(earlier.line)")
            }
            keys.append(key)
            entries[key] = entry
        }

        fileprivate mutating func addTable(_ table: Table, toArray name: String) throws(ConfigError) {
            guard let entry = entries[name] else { return try add(name, Entry(value: .tables([table]), line: table.line)) }
            guard case .tables(let earlier) = entry.value else {
                throw ConfigError(line: table.line, "\"\(name)\" is already set on line \(entry.line)")
            }
            entries[name]!.value = .tables(earlier + [table])
        }
    }

    public static func parse(_ text: String) throws(ConfigError) -> Table {
        var parser = Parser(text)
        return try parser.document()
    }
}

private struct Parser {
    private let text: [Unicode.Scalar]
    private var position = 0
    private var line = 1

    init(_ text: String) {
        self.text = Array(text.unicodeScalars)
        // Some editors put a byte order mark at the start.
        if self.text.first == "\u{FEFF}" { position = 1 }
    }

    // MARK: Lines

    mutating func document() throws(ConfigError) -> TOML.Table {
        var root = TOML.Table(line: 1)
        while true {
            try skipEmptyLines()
            guard let next = peek else { return root }
            guard next == "[" else {
                let (key, entry) = try keyAndValue()
                try endOfLine()
                try root.add(key, entry)
                continue
            }
            let start = line
            position += 1
            let isArray = take("[")
            skipSpaces()
            let name = try key()
            skipSpaces()
            guard take("]"), !isArray || take("]") else {
                throw error("expected \"\(isArray ? "]]" : "]")\" after \"\(name)\"")
            }
            try endOfLine()
            let table = try tableBody(line: start)
            if isArray {
                try root.addTable(table, toArray: name)
            } else {
                try root.add(name, TOML.Entry(value: .table(table), line: start))
            }
        }
    }

    private mutating func tableBody(line start: Int) throws(ConfigError) -> TOML.Table {
        var table = TOML.Table(line: start)
        while true {
            try skipEmptyLines()
            guard let next = peek, next != "[" else { return table }
            let (key, entry) = try keyAndValue()
            try endOfLine()
            try table.add(key, entry)
        }
    }

    private mutating func keyAndValue() throws(ConfigError) -> (String, TOML.Entry) {
        let start = line
        let key = try key()
        skipSpaces()
        guard take("=") else { throw error("expected \"=\" after \"\(key)\"") }
        skipSpaces()
        return (key, TOML.Entry(value: try value(), line: start))
    }

    private mutating func key() throws(ConfigError) -> String {
        let key: String
        if peek == "\"" || peek == "'" {
            key = try string()
        } else {
            key = takeWhile(Self.isBareKey)
            guard !key.isEmpty else { throw error("expected a name, but found \(found)") }
        }
        skipSpaces()
        if peek == "." { throw error("names with dots aren't supported. Put \"\(key)\" in quotes if the dot is part of it") }
        return key
    }

    // MARK: Values

    private mutating func value() throws(ConfigError) -> TOML.Value {
        switch peek {
        case "\"", "'": return .string(try string())
        case "[": return try array()
        case "{": return try inlineTable()
        case nil, "\n", "\r", "#": throw error("expected a value after \"=\"")
        default: break
        }
        let word = takeWhile { Self.isBareKey($0) || $0 == "+" || $0 == "." || $0 == ":" }
        switch word {
        case "": throw error("expected a value, but found \(found)")
        case "true": return .boolean(true)
        case "false": return .boolean(false)
        default: return try number(word)
        }
    }

    private func number(_ word: String) throws(ConfigError) -> TOML.Value {
        let unsigned = word.first == "-" || word.first == "+" ? word.dropFirst() : word[...]
        guard let first = unsigned.first, first.isASCII, first.isNumber else {
            throw error("\"\(word)\" needs quotes, unless it is a number, true or false")
        }
        let parts = unsigned.split(separator: ".", omittingEmptySubsequences: false)
        let isPlain = parts.count <= 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
        guard isPlain, parts[0].count == 1 || first != "0" else {
            throw error("\"\(word)\" isn't supported. Use a number like 4 or 0.5, or put it in quotes")
        }
        if parts.count == 2 {
            if let decimal = Double(word) { return .decimal(decimal) }
        } else if let integer = Int(word) {
            return .integer(integer)
        }
        throw error("\"\(word)\" is too large")
    }

    private mutating func array() throws(ConfigError) -> TOML.Value {
        let start = line
        position += 1
        var items: [TOML.Entry] = []
        while true {
            // An array can go over several lines.
            try skipEmptyLines()
            if take("]") { return .array(items) }
            guard peek != nil else { throw ConfigError(line: start, "this \"[\" is never closed") }
            let itemLine = line
            items.append(TOML.Entry(value: try value(), line: itemLine))
            try skipEmptyLines()
            if take(",") { continue }
            guard peek == "]" else {
                if peek == nil { throw ConfigError(line: start, "this \"[\" is never closed") }
                throw error("expected \",\" or \"]\", but found \(found)")
            }
        }
    }

    private mutating func inlineTable() throws(ConfigError) -> TOML.Value {
        var table = TOML.Table(line: line)
        position += 1
        skipSpaces()
        if take("}") { return .table(table) }
        while true {
            skipSpaces()
            let (key, entry) = try keyAndValue()
            try table.add(key, entry)
            skipSpaces()
            if take("}") { return .table(table) }
            guard take(",") else { throw error("expected \",\" or \"}\" on the same line, but found \(found)") }
        }
    }

    private mutating func string() throws(ConfigError) -> String {
        let quote = text[position]
        if text[position...].starts(with: [quote, quote, quote]) {
            throw error("strings with three quotes aren't supported")
        }
        position += 1
        var result = String.UnicodeScalarView()
        while let next = peek, next != "\n", next != "\r" {
            position += 1
            if next == quote { return String(result) }
            if isControl(next) { throw error("a string can't contain control characters") }
            // Single quotes take everything literally.
            result.append(next == "\\" && quote == "\"" ? try escape() : next)
        }
        throw error("the closing quote is missing")
    }

    private mutating func escape() throws(ConfigError) -> Unicode.Scalar {
        guard let code = peek, !isControl(code) else { throw error("the closing quote is missing") }
        position += 1
        switch code {
        case "\"", "\\": return code
        case "n": return "\n"
        case "t": return "\t"
        case "r": return "\r"
        case "b": return "\u{8}"
        case "f": return "\u{C}"
        case "u", "U":
            let count = code == "u" ? 4 : 8
            let digits = String(String.UnicodeScalarView(text[position...].prefix(count)))
            guard digits.count == count, digits.allSatisfy(\.isHexDigit), let number = UInt32(digits, radix: 16),
                let scalar = Unicode.Scalar(number)
            else { throw error("\"\\\(code)\" needs \(count) hexadecimal digits that stand for a character") }
            position += count
            return scalar
        default:
            throw error("\"\\\(code)\" isn't a valid escape. Write \"\\\\\" for a backslash")
        }
    }

    // MARK: Characters

    private var peek: Unicode.Scalar? {
        position < text.count ? text[position] : nil
    }

    private var found: String {
        switch peek {
        case nil: "the end of the file"
        case "\n", "\r": "the end of the line"
        case let next?: "\"\(next)\""
        }
    }

    private func error(_ message: String) -> ConfigError {
        ConfigError(line: line, message)
    }

    private static func isBareKey(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "a"..."z", "A"..."Z", "0"..."9", "-", "_": true
        default: false
        }
    }

    private func isControl(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value < 0x20 && scalar != "\t") || scalar.value == 0x7F
    }

    private mutating func take(_ scalar: Unicode.Scalar) -> Bool {
        guard peek == scalar else { return false }
        position += 1
        return true
    }

    private mutating func takeWhile(_ isIncluded: (Unicode.Scalar) -> Bool) -> String {
        var result = String.UnicodeScalarView()
        while let next = peek, isIncluded(next) {
            result.append(next)
            position += 1
        }
        return String(result)
    }

    private mutating func skipSpaces() {
        while peek == " " || peek == "\t" { position += 1 }
    }

    private mutating func skipComment() throws(ConfigError) {
        guard take("#") else { return }
        while let next = peek, next != "\n", next != "\r" {
            if isControl(next) { throw error("a comment can't contain control characters") }
            position += 1
        }
    }

    /// Takes one line ending, and says whether there was one.
    private mutating func takeNewline() throws(ConfigError) -> Bool {
        if take("\r"), peek != "\n" { throw error("the line ends in a way that TOML doesn't allow") }
        guard take("\n") else { return false }
        line += 1
        return true
    }

    private mutating func skipEmptyLines() throws(ConfigError) {
        repeat {
            skipSpaces()
            try skipComment()
        } while try takeNewline()
    }

    private mutating func endOfLine() throws(ConfigError) {
        skipSpaces()
        try skipComment()
        guard peek != nil else { return }
        let found = found
        guard try takeNewline() else { throw error("expected the end of the line, but found \(found)") }
    }
}
