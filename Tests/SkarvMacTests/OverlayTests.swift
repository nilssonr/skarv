import AppKit
import SkarvCore
import Testing

@testable import SkarvMac

@MainActor
struct OverlayTests {
    @Test func neverTakeFocusOrClicks() {
        for panel in [DropPreview.makePanel(), FocusBorder.makePanel(BorderStyle()), CheatSheetPanel.makePanel()] {
            #expect(panel.ignoresMouseEvents)
            #expect(!panel.canBecomeKey)
            #expect(!panel.canBecomeMain)
            #expect(panel.styleMask.contains(.nonactivatingPanel))
        }
    }

    @Test(arguments: [0, 17, 100]) func theCheatSheetFitsASmallDisplay(shortcuts: Int) {
        let bindings = (0..<shortcuts).map { number in
            Binding(
                text: "", line: number, shortcut: Shortcut(key: .character("a"), modifiers: [.cmd, .alt]),
                action: .open(app: "An app \(number)", new: false))
        }
        let room = NSSize(width: 1240, height: 660)
        let size = CheatSheetPanel.makeView(CheatSheet(bindings) { $0 }, key: .lshift, fitting: room).fittingSize
        #expect(size.width > 200 && size.width <= room.width)
        #expect(size.height > 80 && size.height <= room.height)
    }
}
