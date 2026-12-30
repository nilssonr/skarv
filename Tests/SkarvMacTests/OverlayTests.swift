import AppKit
import SkarvCore
import Testing

@testable import SkarvMac

@MainActor
struct OverlayTests {
    @Test func neverTakeFocusOrClicks() {
        for panel in [DropPreview.makePanel(), FocusBorder.makePanel(BorderStyle())] {
            #expect(panel.ignoresMouseEvents)
            #expect(!panel.canBecomeKey)
            #expect(!panel.canBecomeMain)
            #expect(panel.styleMask.contains(.nonactivatingPanel))
        }
    }
}
