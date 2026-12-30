import SkarvCore
import Testing

@testable import SkarvMac

struct WindowListTests {
    private func window(_ id: WindowID, onScreen: Bool = true) -> ListedWindow {
        ListedWindow(
            id: id, app: 1, appName: "App", frame: Rect(x: 0, y: 0, width: 10, height: 10), isOnScreen: onScreen)
    }

    @Test func windowsGoFromFrontToBack() {
        let windows = [window(4, onScreen: false), window(1), window(2), window(3, onScreen: false)]
        #expect(WindowList.sort(windows, frontToBack: [9, 2, 1]).map(\.id) == [2, 1, 3, 4])
    }
}
