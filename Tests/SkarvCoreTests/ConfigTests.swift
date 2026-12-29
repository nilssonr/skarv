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

    @Test func settingsThatAreLeftOutKeepTheirDefault() throws {
        #expect(try Config(toml: "") == Config())
        #expect(try Config(toml: "[layout]\ngap = 0").padding == 4)
    }

    @Test(arguments: [
        ("[layuot]", 1, "unknown setting \"layuot\" in the file. Expected layout or float"),
        ("[layout]\ngaps = 4", 2, "unknown setting \"gaps\" in [layout]. Expected gap or padding"),
        ("[layout]\ngap = \"4\"", 2, "\"gap\" must be a number from 0 to 200"),
        ("[layout]\n\ngap = -1", 3, "\"gap\" must be a number from 0 to 200"),
        ("layout = 4", 1, "\"layout\" must be a table, written as [layout]"),
        ("[float]\napp = \"X\"", 1, "\"float\" must be written as [[float]], once for every rule"),
        ("[[float]]", 1, "[[float]] needs \"app\", with a name or bundle identifier"),
        ("[[float]]\napp = true", 2, "\"app\" must be text in quotes"),
        ("[[float]]\napp = \"X\"\ntitle = \"Y\"", 3, "unknown setting \"title\" in [[float]]. Expected app"),
    ])
    func aMistakeNamesTheLineAndWhatWasExpected(text: String, line: Int, message: String) {
        #expect(throws: ConfigError(line: line, message)) { try Config(toml: text) }
    }
}
