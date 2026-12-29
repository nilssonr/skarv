import Testing

@testable import SkarvCore

struct LayoutTests {
    var layout = Layout(gap: 4, padding: 4)
    let left = Screen(id: 1, frame: Rect(x: 0, y: 0, width: 1800, height: 1169), area: Rect(x: 0, y: 36, width: 1800, height: 1133))
    let right = Screen(
        id: 2, frame: Rect(x: 1800, y: 0, width: 1000, height: 2100), area: Rect(x: 1800, y: 0, width: 1000, height: 2000))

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

    @Test mutating func windowsThatArriveTogetherKeepTheirOrder() {
        let four = (1...4).map { window($0, x: Double($0) * 100) }
        var frames = layout.update(screens: [left], windows: four)
        #expect(layout.trees[1]?.windows == [1, 2, 3, 4])

        // The same windows come back in the same places, for example after another Space was shown.
        _ = layout.update(screens: [left], windows: [])
        let returned = four.map { ListedWindow(id: $0.id, app: 1, appName: "App", frame: frames[$0.id]!, isOnScreen: true) }
        #expect(layout.update(screens: [left], windows: returned) == frames)

        frames = layout.update(screens: [left], windows: [window(5, x: 1), window(6, x: 2)] + returned)
        #expect(layout.trees[1]?.windows == [1, 5, 6, 2, 3, 4])
    }

    /// Every tab is a window of its own, and only the selected one is on screen.
    @Test mutating func anotherTabTakesThePlaceOfTheOneBefore() {
        _ = layout.update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        _ = layout.update(screens: [left], windows: [window(3, x: 10), window(2, x: 900)])
        #expect(layout.trees[1]?.windows == [3, 2])
    }

    @Test mutating func eachScreenHasItsOwnTree() {
        let frames = layout.update(screens: [left, right], windows: [window(1), window(2, x: 2000)])
        #expect(layout.trees[1]?.windows == [1])
        #expect(frames[2] == Rect(x: 1804, y: 4, width: 992, height: 1992))
    }

    @Test mutating func aWindowBehindTheDockOrPastTheEdgeStaysOnTheNearestScreen() {
        var behindDock = window(1, x: 2000)
        behindDock.frame.y = 2020
        _ = layout.update(screens: [left, right], windows: [behindDock, window(2, x: 9000)])
        #expect(layout.trees[2]?.windows == [1, 2])
        #expect(layout.trees[1] == nil)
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
