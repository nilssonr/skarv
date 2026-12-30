import Testing

@testable import SkarvCore

struct ShortcutTests {
    @Test func readsKeysAndModifiersInAnyOrder() throws {
        #expect(try Shortcut("alt+h") == Shortcut(key: .character("h"), modifiers: [.alt]))
        #expect(try Shortcut("Shift + ALT + 1") == Shortcut(key: .character("1"), modifiers: [.alt, .shift]))
        #expect(try Shortcut("cmd+alt+return") == Shortcut(key: .named(.return), modifiers: [.cmd, .alt]))
        #expect(try Shortcut("ctrl+å") == Shortcut(key: .character("å"), modifiers: [.ctrl]))
        #expect(try Shortcut("cmd++") == Shortcut(key: .character("+"), modifiers: [.cmd]))
        #expect(try Shortcut("f13") == Shortcut(key: .named(.f13), modifiers: []))
        #expect(try Shortcut("alt+f") == Shortcut(key: .character("f"), modifiers: [.alt]))
    }

    @Test func leftAndRightCtrlAreDifferent() throws {
        #expect(try Shortcut("lctrl+alt+h") == Shortcut(key: .character("h"), modifiers: [.ctrl, .alt], controlSide: .left))
        #expect(try Shortcut("rctrl+alt+h").controlSide == .right)
        #expect(try !Shortcut("lctrl+h").conflicts(with: Shortcut("rctrl+h")))
        #expect(try Shortcut("lctrl+h").conflicts(with: Shortcut("ctrl+h")))
        #expect(try Shortcut("ctrl+alt+h").conflicts(with: Shortcut("alt+ctrl+h")))
        #expect(try !Shortcut("ctrl+h").conflicts(with: Shortcut("ctrl+shift+h")))
    }

    @Test(arguments: [
        ("", "it must end with a key, such as alt+h"),
        ("alt+", "it must end with a key, such as alt+h"),
        ("alt+shift", "it must end with a key, such as alt+h"),
        ("option+h", "\"option\" isn't a modifier. Use cmd, alt, ctrl, lctrl, rctrl or shift"),
        ("alt+h+j", "\"h\" isn't a modifier. Use cmd, alt, ctrl, lctrl, rctrl or shift"),
        ("alt+alt+h", "alt is there twice"),
        ("lctrl+rctrl+h", "ctrl is there twice"),
        ("h", "it needs cmd, alt or ctrl, because the key would no longer work for typing"),
        ("shift+h", "it needs cmd, alt or ctrl, because the key would no longer work for typing"),
        ("return", "it needs cmd, alt or ctrl, because the key would no longer work for typing"),
    ])
    func aMistakeSaysWhatWasExpected(text: String, message: String) {
        #expect(throws: Shortcut.Mistake(message: message)) { try Shortcut(text) }
    }

    @Test func anUnknownKeyListsTheOnesThatExist() {
        let mistake = #expect(throws: Shortcut.Mistake.self) { try Shortcut("alt+enter") }
        #expect(mistake?.message.hasPrefix("\"enter\" isn't a key. Use one character, f1 to f20, or return, space, tab") == true)
    }
}
