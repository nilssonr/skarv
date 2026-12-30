import Testing

@testable import SkarvCore

struct ConfigTests {
    @Test func readsEverySetting() throws {
        let config = try Config(
            toml: """
                [layout]
                gap = 8
                padding = 2.5
                [[float]]
                app = "Calculator"
                [[float]]
                app = "com.example.player"
                """)
        #expect(config.gap == 8)
        #expect(config.padding == 2.5)
        #expect(config.floating.apps == ["com.apple.systempreferences", "Calculator", "com.example.player"])
    }

    @Test func namesAWrongDirection() {
        let message = "\"focus wset\" for \"alt+h\": \"wset\" isn't a direction. Use west, south, north or east"
        #expect(throws: ConfigError(line: 2, message)) { try Config(toml: "[shortcuts]\n\"alt+h\" = \"focus wset\"") }
    }

    @Test func readsTheKeyForTheCheatSheet() throws {
        #expect(try Config(toml: "").sheetKey == .lshift)
        #expect(try Config(toml: "[cheatsheet]\nkey = \"rctrl\"").sheetKey == .rctrl)
        #expect(try Config(toml: "[cheatsheet]\nkey = \"none\"").sheetKey == nil)
        #expect(throws: ConfigError(line: 2, "\"key\" must be lshift, rshift, lctrl, rctrl, lalt, ralt, lcmd, rcmd or none")) {
            try Config(toml: "[cheatsheet]\nkey = \"shift\"")
        }
    }

    @Test func readsShortcuts() throws {
        let config = try Config(
            toml: """
                [shortcuts]
                "cmd+alt+return" = { open = "Ghostty", new = true }
                "lctrl+alt+t" = { open = "com.apple.Terminal" }
                "alt+h" = "focus west"
                "alt+shift+l" = "warp east"
                """)
        #expect(config.shortcuts.map(\.action) == [.open(app: "Ghostty", new: true), .open(app: "com.apple.Terminal", new: false), .focus(.west), .warp(.east)])
        #expect(config.shortcuts.map(\.line) == [2, 3, 4, 5])
        #expect(config.shortcuts[1].shortcut.controlSide == .left)
    }

    @Test func settingsThatAreLeftOutKeepTheirDefault() throws {
        #expect(try Config(toml: "") == Config())
        #expect(try Config(toml: "[layout]\ngap = 0").padding == 4)
    }

    @Test(arguments: [
        ("[layuot]", 1, "unknown setting \"layuot\" in the file. Expected layout, border, drop, cheatsheet, shortcuts, float or minimum"),
        ("[layout]\ngaps = 4", 2, "unknown setting \"gaps\" in [layout]. Expected gap or padding"),
        ("[layout]\ngap = \"4\"", 2, "\"gap\" must be a number from 0 to 200"),
        ("[layout]\n\ngap = -1", 3, "\"gap\" must be a number from 0 to 200"),
        ("[drop]\ncolor = \"blue\"", 2, "\"color\" must be a color such as \"#0a84ff\""),
        ("[drop]\ncolor = 255", 2, "\"color\" must be a color such as \"#0a84ff\""),
        ("layout = 4", 1, "\"layout\" must be a table, written as [layout]"),
        ("[float]\napp = \"X\"", 1, "\"float\" must be written as [[float]], once for every rule"),
        ("[shortcuts]\nalt = { open = \"X\" }", 2, "\"alt\" isn't a shortcut: it must end with a key, such as alt+h"),
        (
            "[shortcuts]\n\"lctrl+alt+h\" = { open = \"X\" }\n\"alt+ctrl+h\" = { open = \"Y\" }", 3,
            "\"alt+ctrl+h\" is the same shortcut as \"lctrl+alt+h\" on line 2"
        ),
        ("[shortcuts]\n\"alt+h\" = \"fly\"", 2, "\"alt+h\" needs an action: \(Action.examples)"),
        ("[shortcuts]\n\"alt+h\" = { new = true }", 2, "\"alt+h\" needs \"open\", with a name or bundle identifier"),
        ("[shortcuts]\n\"alt+h\" = { open = \"X\", new = 1 }", 2, "\"new\" must be true or false"),
        (
            "[shortcuts]\n\"alt+h\" = { open = \"X\", nwe = true }", 2,
            "unknown setting \"nwe\" in \"alt+h\". Expected open or new"
        ),
        ("[[float]]", 1, "[[float]] needs \"app\", with a name or bundle identifier"),
        ("[[float]]\napp = true", 2, "\"app\" must be text in quotes"),
        ("[[float]]\napp = \"X\"\ntitle = \"Y\"", 3, "unknown setting \"title\" in [[float]]. Expected app"),
    ])
    func aMistakeNamesTheLineAndWhatWasExpected(text: String, line: Int, message: String) {
        #expect(throws: ConfigError(line: line, message)) { try Config(toml: text) }
    }

    @Test func readsColors() throws {
        let color = try Config(toml: "[drop]\ncolor = \"#FF8000\"").dropColor
        #expect(color == Color("#ff8000"))
        #expect((color.red, color.green, color.blue) == (1, 128.0 / 255, 0))
        for text in ["", "#", "ff8000", "#ff800", "#ff80000", "#gg0000", "#+f8000", "# f8000"] { #expect(Color(text) == nil) }
    }

    @Test func readsTheBorder() throws {
        let border = try Config(toml: "[border]\nwidth = 0\nradius = 10\ncolor = \"#ffffff\"").border
        #expect((border.width, border.radius) == (0, 10))
        #expect(border.color == Color("#ffffff"))
        #expect(throws: ConfigError(line: 2, "\"width\" must be a number from 0 to 20")) { try Config(toml: "[border]\nwidth = 21") }
    }

    @Test func minimumSizesCanBeAddedAndChanged() throws {
        #expect(Config().minimums.minimum(name: "Finder", bundle: "com.apple.finder") == Size(width: 600, height: 350))
        #expect(Config().minimums.minimum(name: "Mail", bundle: "com.apple.mail") == nil)
        let config = try Config(
            toml: """
                [[minimum]]
                app = "Mail"
                width = 900

                [[minimum]]
                app = "Finder"
                width = 0
                height = 0
                """)
        #expect(config.minimums.minimum(name: "Mail", bundle: "com.apple.mail") == Size(width: 900, height: 0))
        #expect(config.minimums.minimum(name: "Finder", bundle: "com.apple.finder") == Size(width: 0, height: 0))
        #expect(throws: ConfigError.self) { try Config(toml: "[[minimum]]\napp = \"Mail\"") }
        #expect(throws: ConfigError.self) { try Config(toml: "[[minimum]]\nwidth = 5") }
        #expect(throws: ConfigError.self) { try Config(toml: "[[minimum]]\napp = \"Mail\"\nwidth = -5") }
    }
}
