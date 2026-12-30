import AppKit
import Testing

@testable import SkarvMac

@MainActor
struct DropPreviewTests {
    @Test func neverTakesFocusOrClicks() {
        let panel = DropPreview.makePanel()
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
    }
}
