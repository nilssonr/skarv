import Testing

@testable import SkarvCore

struct LayoutTests {
    var layout = Layout(gap: 4, padding: 4)
    let left = Screen(id: 1, area: Rect(x: 0, y: 36, width: 1800, height: 1133))
    let right = Screen(id: 2, area: Rect(x: 1800, y: 0, width: 1000, height: 2000))

    private func window(_ id: WindowID, x: Double = 100) -> ListedWindow {
        ListedWindow(
            id: id, app: 1, appName: "App", frame: Rect(x: x, y: 100, width: 100, height: 100), isOnScreen: true)
    }

    @Test mutating func aWindowIsPlacedInsideThePadding() {
        #expect(layout.update(screens: [left], windows: [window(1)]) == [1: Rect(x: 4, y: 40, width: 1792, height: 1125)])
    }

    @Test mutating func aNewWindowIsPlacedBesideTheOneThatHadFocus() {
        _ = layout.update(screens: [left], windows: [window(1)])
        _ = layout.update(screens: [left], windows: [window(2), window(1)])
        // 1 is in front of 2 now, so 3 shares its place.
        _ = layout.update(screens: [left], windows: [window(3), window(1), window(2)])
        #expect(layout.trees[1]?.windows == [1, 3, 2])
    }

    @Test mutating func windowsThatAreThereAtTheStartKeepTheirOrder() {
        _ = layout.update(screens: [left], windows: [window(1, x: 900), window(2, x: 10)])
        #expect(layout.trees[1]?.windows == [2, 1])
    }

    @Test mutating func eachScreenHasItsOwnTree() {
        let frames = layout.update(screens: [left, right], windows: [window(1), window(2, x: 2000), window(3, x: 9000)])
        #expect(layout.trees[1]?.windows == [1, 3])
        #expect(frames[2] == Rect(x: 1804, y: 4, width: 992, height: 1992))
    }

    @Test mutating func windowsOfARemovedScreenMoveToAnother() {
        _ = layout.update(screens: [left, right], windows: [window(1), window(2, x: 2000)])
        _ = layout.update(screens: [left], windows: [window(1), window(2, x: 2000)])
        #expect(layout.trees[1]?.windows == [1, 2])
        #expect(layout.trees[2] == nil)
    }

    @Test mutating func aClosedWindowLeavesNoHole() {
        _ = layout.update(screens: [left], windows: [window(1), window(2)])
        #expect(layout.update(screens: [left], windows: [window(2)]) == [2: Rect(x: 4, y: 40, width: 1792, height: 1125)])
        #expect(layout.update(screens: [left], windows: []).isEmpty)
    }
}
