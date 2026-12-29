import Testing

@testable import SkarvCore

struct TOMLTests {
    private func value(_ text: String) throws -> TOML.Value? {
        try TOML.parse("key = \(text)")["key"]?.value
    }

    @Test(arguments: [
        ("\"a \\\"b\\\" \\\\ \\t \\u00e5 \\U0001F600\"", TOML.Value.string("a \"b\" \\ \t å 😀")),
        ("'C:\\new # \"x\"'", .string("C:\\new # \"x\"")), ("\"\"", .string("")),
        ("0", .integer(0)), ("-12", .integer(-12)), ("+7", .integer(7)), ("0.5", .decimal(0.5)), ("-1.25", .decimal(-1.25)),
        ("true", .boolean(true)), ("false", .boolean(false)), ("[]", .array([])),
    ])
    func readsValues(text: String, expected: TOML.Value) throws {
        #expect(try value(text) == expected)
        #expect(try value("\(text)  # a comment") == expected)
    }

    @Test func readsTablesAndKeepsTheOrderAndLines() throws {
        let root = try TOML.parse(
            """
            # A comment
            top = 1

            [layout]  # another
            gap = 4
            "with space" = true
            [[float]]
            app = "A"
            [[float]]
            app = "B"
            """)
        #expect(root.keys == ["top", "layout", "float"])
        guard case .table(let layout) = root["layout"]?.value, case .tables(let rules) = root["float"]?.value else {
            Issue.record("not tables")
            return
        }
        #expect(layout.keys == ["gap", "with space"])
        #expect(layout["with space"] == TOML.Entry(value: .boolean(true), line: 6))
        #expect(rules.map(\.line) == [7, 9])
        #expect(rules.map { $0["app"]?.value } == [.string("A"), .string("B")])
    }

    @Test func readsArraysOverSeveralLinesAndInlineTables() throws {
        let root = try TOML.parse("list = [ # first\n  1,\n\n  [2, 3],\n]\nopen = { app = \"X\", new = true }\nlast = {}")
        guard case .array(let items) = root["list"]?.value, case .table(let open) = root["open"]?.value else {
            Issue.record("not an array and a table")
            return
        }
        #expect(items.map(\.line) == [2, 4])
        #expect(items[0].value == .integer(1))
        #expect(open["app"]?.value == .string("X"))
        #expect(open["new"]?.value == .boolean(true))
        #expect(root["open"]?.line == 6)
    }

    @Test func windowsLineEndingsAndAByteOrderMarkWork() throws {
        let root = try TOML.parse("\u{FEFF}a = 1\r\n[b]\r\nc = 2 # x\r\n")
        #expect(root["a"]?.value == .integer(1))
        #expect(root["b"]?.line == 2)
    }

    @Test func anEmptyFileIsAnEmptyTable() throws {
        #expect(try TOML.parse("").keys.isEmpty)
        #expect(try TOML.parse("\n  # only this").keys.isEmpty)
    }

    @Test(arguments: [
        ("a = 1\na = 2", 2, "\"a\" is already set on line 1"),
        ("[a]\n[b]\n[a]", 3, "\"a\" is already set on line 1"),
        ("[a]\n[[a]]", 2, "\"a\" is already set on line 1"),
        ("[[a]]\n[a]", 2, "\"a\" is already set on line 1"),
        ("a = { b = 1, b = 2 }", 1, "\"b\" is already set on line 1"),
        ("a", 1, "expected \"=\" after \"a\""),
        ("a =", 1, "expected a value after \"=\""),
        ("a = # x", 1, "expected a value after \"=\""),
        ("= 1", 1, "expected a name, but found \"=\""),
        ("\n[a\nb = 1", 2, "expected \"]\" after \"a\""),
        ("[[a]\n", 1, "expected \"]]\" after \"a\""),
        ("[]", 1, "expected a name, but found \"]\""),
        ("a = 1 b = 2", 1, "expected the end of the line, but found \"b\""),
        ("a = \"x", 1, "the closing quote is missing"),
        ("a = \"x\n\"", 1, "the closing quote is missing"),
        ("a = \"x\\", 1, "the closing quote is missing"),
        ("a = \"x\\\nb = 1", 1, "the closing quote is missing"),
        ("a = \"\\q\"", 1, "\"\\q\" isn't a valid escape. Write \"\\\\\" for a backslash"),
        ("a = \"\\u12\"", 1, "\"\\u\" needs 4 hexadecimal digits that stand for a character"),
        ("a = \"\\ud800\"", 1, "\"\\u\" needs 4 hexadecimal digits that stand for a character"),
        ("a = [1,\n2", 1, "this \"[\" is never closed"),
        ("a = [1 2]", 1, "expected \",\" or \"]\", but found \"2\""),
        ("a = { b = 1\n}", 1, "expected \",\" or \"}\" on the same line, but found the end of the line"),
        ("a = { b = 1, }", 1, "expected a name, but found \"}\""),
        ("a = hello", 1, "\"hello\" needs quotes, unless it is a number, true or false"),
        ("a = 99999999999999999999", 1, "\"99999999999999999999\" is too large"),
        ("a = 1\rb = 2", 1, "the line ends in a way that TOML doesn't allow"),
    ])
    func namesTheLineOfAMistake(text: String, line: Int, message: String) {
        #expect(throws: ConfigError(line: line, message)) { try TOML.parse(text) }
    }

    /// Valid TOML that skarv doesn't read must be an error too.
    @Test(arguments: [
        "a.b = 1", "[a.b]", "a = \"\"\"x\"\"\"", "a = '''x'''", "a = 0x1F", "a = 1_000", "a = 1e3", "a = inf", "a = nan",
        "a = 1979-05-27", "a = 07:32:00", "a = 007", "a = 1.", "a = .5",
    ])
    func unsupportedTOMLIsAnError(text: String) {
        #expect(throws: ConfigError.self) { try TOML.parse(text) }
    }

    /// Cuts and damages a correct file everywhere. The parser must always answer, and never crash.
    @Test func damagedFilesNeverCrash() {
        let file = Array("a = [1, { b = \"x\\u00e5\" }]\r\n[t]\n'q' = -0.5 # c\n[[l]]\nx = true\n".unicodeScalars)
        for position in file.indices {
            _ = try? TOML.parse(String(String.UnicodeScalarView(file[..<position])))
            for scalar in "\"'[]{}=,.#\\\n\r\0 1x".unicodeScalars {
                var damaged = file
                damaged[position] = scalar
                _ = try? TOML.parse(String(String.UnicodeScalarView(damaged)))
            }
        }
    }
}
