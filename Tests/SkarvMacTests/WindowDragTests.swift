import Foundation
import Testing

@testable import SkarvMac

@MainActor
struct WindowDragTests {
    private let file = URL.temporaryDirectory.appending(path: "skarv-drag-\(UUID().uuidString).json")

    /// Window 0 doesn't exist, so this changes nothing on the Mac that runs the test.
    @Test(arguments: [#"{"window":0}"#, "half a fi"]) func aDragFromBeforeIsEndedAtTheStart(text: String) throws {
        try Data(text.utf8).write(to: file)
        let drag = WindowDrag(file: file)
        #expect(!drag.isActive)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aDesktopWithoutAShortcutIsRefused() async {
        let drag = WindowDrag(file: file)
        #expect(await drag.move(0, to: 1, number: 17) == "macOS has no shortcut for desktop 17")
        #expect(!drag.isActive)
    }
}
