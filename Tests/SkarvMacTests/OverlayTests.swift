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

    @Test func messagesTakeClicksButNoFocus() {
        let panel = ProblemPanel.makePanel()
        #expect(!panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
    }

    @Test func aClickAnywhereOnAMessageClosesOnlyThatOne() throws {
        var closed: [String] = []
        let view = ProblemPanel.makeView(["first", "second"]) { closed.append($0) }
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        #expect(view.frame.width > 300 && view.frame.height > 80)
        // The second message is below the first.
        for x in [10, view.bounds.midX, view.bounds.maxX - 10] {
            let hit = try #require(view.hitTest(NSPoint(x: x, y: view.isFlipped ? view.bounds.maxY - 25 : 25)))
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 0))
            hit.mouseUp(with: event)
        }
        #expect(closed == ["second", "second", "second"])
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
