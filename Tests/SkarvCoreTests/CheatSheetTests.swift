import Testing

@testable import SkarvCore

struct CheatSheetTests {
    @Test func groupsAndNamesEveryKindOfAction() throws {
        let config = try Config(
            toml: """
                [shortcuts]
                "cmd+alt+return" = { open = "com.apple.Terminal", new = true }
                "alt+s" = { open = "Safari" }
                "alt+h" = "focus west"
                "lctrl+l" = "navigate east"
                "alt+shift+l" = "warp east"
                "lctrl+alt+j" = "resize south 50"
                "ctrl+alt+e" = "balance"
                "alt+shift+space" = "toggle float"
                "alt+f" = "toggle zoom"
                "f5" = "toggle fullscreen"
                "alt+k" = "focus north"
                "alt+shift+2" = "move to desktop 2"
                """)
        let sheet = CheatSheet(config.shortcuts) { $0 == "com.apple.Terminal" ? "Terminal" : $0 }
        #expect(
            sheet.groups.map { "\($0.title): " + $0.rows.map { "\($0.name) \($0.keys)" }.joined(separator: ", ") } == [
                "Focus: Focus left ⌥H, Pane or window right left ⌃L, Focus up ⌥K",
                "Move: Move right ⌥⇧L",
                "Resize: Resize down by 50 left ⌃⌥J",
                "Window: Same size for all ⌃⌥E, Float ⌥⇧Space, Zoom ⌥F, Full screen F5",
                "Desktops: Send to desktop 2 ⌥⇧2",
                "Apps: New Terminal ⌥⌘↩, Safari ⌥S",
            ])
    }

    private func sheet(_ sizes: [Int]) -> CheatSheet {
        var sheet = CheatSheet([]) { $0 }
        sheet.groups = sizes.map { size in .init(title: "\(size)", rows: (0..<size).map { .init(name: "\($0)", keys: "") }) }
        return sheet
    }

    @Test func columnsAreAboutEquallyLong() {
        #expect(sheet([4, 4, 4, 4, 4, 8]).columns(lines: 40).map { $0.map(\.rows.count) } == [[4, 4], [4, 4], [4, 8]])
        #expect(sheet([3]).columns(lines: 40).map { $0.map(\.rows.count) } == [[3]])
        #expect(sheet([]).columns(lines: 40).isEmpty)
    }

    @Test(arguments: [0, 1, 2, 5, 12, 30]) func columnsNeverGetTooLongOrLoseShortcuts(lines: Int) {
        let sheet = sheet([4, 30, 1, 5])
        let columns = sheet.columns(lines: lines)
        for column in columns { #expect(column.reduce(-1) { $0 + $1.rows.count + 2 } <= max(lines, 2)) }
        #expect(columns.joined().flatMap(\.rows) == sheet.groups.flatMap(\.rows))
        #expect(columns.joined().map(\.title).filter { !$0.isEmpty } == sheet.groups.map(\.title))
    }
}
