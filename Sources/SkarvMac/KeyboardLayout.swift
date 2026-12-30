import Carbon.HIToolbox
import SkarvCore

/// Finds the key that types a character in the keyboard layout that is in use now.
@MainActor
struct KeyboardLayout {
    private var codes: [Character: UInt32] = [:]
    /// Some layouts have other characters while cmd is down, such as Dvorak - QWERTY ⌘.
    private var codesWithCmd: [Character: UInt32] = [:]

    init() {
        // A layout without latin letters, such as Greek, has a second one for shortcuts.
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()] {
            guard let source = source?.takeRetainedValue(),
                let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else { continue }
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
            data.withUnsafeBytes { bytes in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
                for code in UInt16(0)..<128 where !Self.isKeypad(code) {
                    if let character = Self.character(code, layout), codes[character] == nil {
                        codes[character] = UInt32(code)
                    }
                    if let character = Self.character(code, layout, withCmd: true), codesWithCmd[character] == nil {
                        codesWithCmd[character] = UInt32(code)
                    }
                }
            }
        }
        // On some layouts, such as French, digits need shift. They are found by their position instead.
        for (index, code) in Self.digits.enumerated() {
            let digit = Character("\(index)")
            if codes[digit] == nil { codes[digit] = UInt32(code) }
        }
    }

    func code(for key: Shortcut.Key, withCmd: Bool = false) -> UInt32? {
        switch key {
        case .character(let character): (withCmd ? codesWithCmd[character] : nil) ?? codes[character]
        case .named(let name): UInt32(Self.code(for: name))
        }
    }

    private static func character(
        _ code: UInt16, _ layout: UnsafePointer<UCKeyboardLayout>, withCmd: Bool = false
    ) -> Character? {
        var deadKeys: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let error = UCKeyTranslate(
            layout, code, UInt16(kUCKeyActionDisplay), withCmd ? UInt32(cmdKey >> 8) : 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, buffer.count, &length, &buffer)
        guard error == noErr, length > 0 else { return nil }
        let text = String(decoding: buffer.prefix(length), as: UTF16.self).lowercased()
        return text.count == 1 ? text.first : nil
    }

    private static func isKeypad(_ code: UInt16) -> Bool {
        (kVK_ANSI_KeypadDecimal...kVK_ANSI_Keypad9).contains(Int(code))
    }

    private static let digits = [
        kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]

    private static func code(for name: Shortcut.NamedKey) -> Int {
        switch name {
        case .return: kVK_Return
        case .space: kVK_Space
        case .tab: kVK_Tab
        case .escape: kVK_Escape
        case .delete: kVK_Delete
        case .left: kVK_LeftArrow
        case .right: kVK_RightArrow
        case .up: kVK_UpArrow
        case .down: kVK_DownArrow
        case .home: kVK_Home
        case .end: kVK_End
        case .pageup: kVK_PageUp
        case .pagedown: kVK_PageDown
        case .f1: kVK_F1
        case .f2: kVK_F2
        case .f3: kVK_F3
        case .f4: kVK_F4
        case .f5: kVK_F5
        case .f6: kVK_F6
        case .f7: kVK_F7
        case .f8: kVK_F8
        case .f9: kVK_F9
        case .f10: kVK_F10
        case .f11: kVK_F11
        case .f12: kVK_F12
        case .f13: kVK_F13
        case .f14: kVK_F14
        case .f15: kVK_F15
        case .f16: kVK_F16
        case .f17: kVK_F17
        case .f18: kVK_F18
        case .f19: kVK_F19
        case .f20: kVK_F20
        }
    }
}
