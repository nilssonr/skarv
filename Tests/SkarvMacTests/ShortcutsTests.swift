import Foundation
import SkarvCore
import Testing

@testable import SkarvMac

@MainActor
struct ShortcutsTests {
    private func bindings(_ texts: String...) throws -> [Binding] {
        try Config(toml: "[shortcuts]\n" + texts.map { "\"\($0)\" = { open = \"X\" }\n" }.joined()).shortcuts
    }

    @Test func theCtrlKeyThatIsDownChoosesTheShortcut() throws {
        let both = try bindings("lctrl+h", "rctrl+h")
        #expect(Shortcuts.choose(from: both, flags: 0x40001)?.text == "lctrl+h")
        #expect(Shortcuts.choose(from: both, flags: 0x42000)?.text == "rctrl+h")
        #expect(Shortcuts.choose(from: [both[0]], flags: 0x42000) == nil)
        #expect(Shortcuts.choose(from: try bindings("ctrl+h"), flags: 0x42000)?.text == "ctrl+h")
    }

    @Test func findsKeysInTheKeyboardLayout() {
        let layout = KeyboardLayout()
        let codes = "abcdefghijklmnopqrstuvwxyz0123456789".map { layout.code(for: .character($0)) }
        #expect(!codes.contains(nil))
        #expect(Set(codes).count == 36)
        #expect(layout.code(for: .character("漢")) == nil)
        let named = Shortcut.NamedKey.allCases.map { layout.code(for: .named($0)) }
        #expect(Set(named).count == Shortcut.NamedKey.allCases.count)
    }

    @Test func findsAppsByNameAndBundleIdentifier() {
        #expect(AppLauncher.find("com.apple.finder")?.lastPathComponent == "Finder.app")
        #expect(AppLauncher.find("Terminal")?.lastPathComponent == "Terminal.app")
        #expect(AppLauncher.find("No Such App") == nil)
    }
}
