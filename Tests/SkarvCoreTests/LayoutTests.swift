import Testing

@testable import SkarvCore

struct LayoutTests {
    var layout = Layout(gap: 4, padding: 4)
    let left = Screen(id: 1, frame: Rect(x: 0, y: 0, width: 1800, height: 1169), area: Rect(x: 0, y: 36, width: 1800, height: 1133), desktop: 10)
    let right = Screen(
        id: 2, frame: Rect(x: 1800, y: 0, width: 1000, height: 2100), area: Rect(x: 1800, y: 0, width: 1000, height: 2000), desktop: 20)

    let one = Layout.Place(screen: 1, desktop: 10)
    let two = Layout.Place(screen: 2, desktop: 20)

    /// Windows are on the desktop of the screen they are on, unless `spaces` says otherwise.
    private mutating func update(
        screens: [Screen], windows: [ListedWindow], spaces: [WindowID: Set<SpaceID>] = [:]
    ) -> [WindowID: Rect] {
        var all = spaces
        for window in windows where all[window.id] == nil {
            let isLeft = screens.count == 1 || window.frame.x < 1800
            all[window.id] = [(isLeft ? screens[0] : screens[1]).desktop!]
        }
        return layout.update(screens: screens, windows: windows, spaces: all)
    }

    private func showing(_ desktop: SpaceID?) -> Screen {
        var screen = left
        screen.desktop = desktop
        return screen
    }

    private func window(_ id: WindowID, x: Double = 100) -> ListedWindow {
        ListedWindow(
            id: id, app: 1, appName: "App", frame: Rect(x: x, y: 100, width: 100, height: 100), isOnScreen: true)
    }

    @Test mutating func aWindowIsPlacedInsideThePadding() {
        #expect(update(screens: [left], windows: [window(1)]) == [1: Rect(x: 4, y: 40, width: 1792, height: 1125)])
    }

    @Test mutating func aNewWindowIsPlacedBesideTheOneThatHadFocus() {
        _ = update(screens: [left], windows: [window(1)])
        _ = update(screens: [left], windows: [window(2), window(1)])
        // 1 is in front of 2 now, so 3 shares its place.
        _ = update(screens: [left], windows: [window(3), window(1), window(2)])
        #expect(layout.trees[one]?.windows == [1, 3, 2])
    }

    @Test mutating func windowsThatAreThereAtTheStartKeepTheirOrder() {
        _ = update(screens: [left], windows: [window(1, x: 900), window(2, x: 10)])
        #expect(layout.trees[one]?.windows == [2, 1])
    }

    @Test mutating func windowsThatArriveTogetherKeepTheirOrder() {
        let four = (1...4).map { window($0, x: Double($0) * 100) }
        var frames = update(screens: [left], windows: four)
        #expect(layout.trees[one]?.windows == [1, 2, 3, 4])

        // The same windows come back in the same places, for example after another Space was shown.
        _ = update(screens: [left], windows: [])
        let returned = four.map { ListedWindow(id: $0.id, app: 1, appName: "App", frame: frames[$0.id]!, isOnScreen: true) }
        #expect(update(screens: [left], windows: returned) == frames)

        frames = update(screens: [left], windows: [window(5, x: 1), window(6, x: 2)] + returned)
        #expect(layout.trees[one]?.windows == [1, 5, 6, 2, 3, 4])
    }

    /// 1 on the left and 2 above 3 on the right, with an edge that was moved.
    private mutating func threeWindows() -> [WindowID: Rect] {
        _ = update(screens: [left], windows: [window(1)])
        _ = update(screens: [left], windows: [window(2), window(1)])
        _ = update(screens: [left], windows: [window(3), window(2), window(1)])
        layout.resize(2, .south, by: 100, screens: [left])
        layout.resize(2, .west, by: 100, screens: [left])
        return update(screens: [left], windows: [window(1), window(2), window(3)])
    }

    @Test(arguments: [[], [10]] as [Set<SpaceID>])
    mutating func aWindowThatComesBackGetsItsOldPlace(desktops: Set<SpaceID>) {
        let before = threeWindows()
        // Full screen has no desktop, and a floating or minimized window is still on its own.
        let without = update(screens: [left], windows: [window(1), window(3)], spaces: [2: desktops])
        #expect(without.count == 2 && without != before)
        #expect(layout.known == [1, 2, 3])
        #expect(update(screens: [left], windows: [window(2), window(1), window(3)]) == before)
    }

    @Test mutating func droppedWindowsSwapPlaces() {
        let before = threeWindows()
        var hasSwapped = layout.swap(1, 3, screens: [left])
        #expect(hasSwapped)
        #expect(layout.places(screens: [left]) == [1: before[3]!, 2: before[2]!, 3: before[1]!])
        let after = update(screens: [left], windows: [window(1), window(2), window(3)])
        #expect(after == [1: before[3]!, 2: before[2]!, 3: before[1]!])
        for other in [1, 99] as [WindowID] {
            hasSwapped = layout.swap(1, other, screens: [left])
            #expect(!hasSwapped)
        }
    }

    @Test mutating func aWindowCanOnlyBeDroppedOnAnotherOne() {
        let places = threeWindows()
        let center = places[3]!.center
        let point = Point(x: center.x, y: center.y)
        #expect(layout.window(at: point, besides: 1, in: places, screens: [left]) == 3)
        #expect(layout.window(at: point, besides: 3, in: places, screens: [left]) == nil)
        // At the edge of the screen there is no window.
        #expect(layout.window(at: Point(x: 1, y: 600), besides: 3, in: places, screens: [left]) == nil)
    }

    @Test mutating func windowsOnOtherScreensDoNotSwap() {
        let places = update(screens: [left, right], windows: [window(1), window(2, x: 1900)])
        let center = places[2]!.center
        #expect(layout.window(at: Point(x: center.x, y: center.y), besides: 1, in: places, screens: [left, right]) == nil)
        let hasSwapped = layout.swap(1, 2, screens: [left, right])
        #expect(!hasSwapped)
    }

    @Test mutating func theOldPlaceIsForgottenIfTheOthersChanged() {
        _ = threeWindows()
        _ = update(screens: [left], windows: [window(1), window(3)], spaces: [2: [10]])
        layout.resize(1, .east, by: 100, screens: [left])
        let changed = update(screens: [left], windows: [window(1), window(3)], spaces: [2: [10]])
        let frames = update(screens: [left], windows: [window(2), window(1), window(3)])
        #expect(frames[3] == changed[3])
        #expect(layout.trees[one]?.windows == [1, 2, 3])
    }

    @Test mutating func theOldPlaceIsKeptWhenAnotherWindowChangesTabs() {
        let left = left
        _ = update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        _ = update(screens: [left], windows: [window(2, x: 900)], spaces: [1: [10]])
        // 3 is another tab of 2.
        _ = update(screens: [left], windows: [window(3, x: 900)], spaces: [1: [10]])
        _ = update(screens: [left], windows: [window(1, x: 10), window(3, x: 900)])
        #expect(layout.trees[one]?.windows == [1, 3])
    }

    @Test mutating func aClosedWindowIsNotRemembered() {
        _ = threeWindows()
        _ = update(screens: [left], windows: [window(1), window(3)])
        #expect(layout.known == [1, 3])
    }

    @Test mutating func aZoomedWindowFillsTheDesktopAndKeepsItsPlace() {
        let before = threeWindows()
        layout.toggleZoom(2)
        #expect(layout.frames(for: before, screens: [left])[2] == Rect(x: 4, y: 40, width: 1792, height: 1125))
        #expect(update(screens: [left], windows: [window(1), window(2), window(3)]) == before)
        // Not while another desktop shows.
        #expect(layout.frames(for: [:], screens: [showing(11)]).isEmpty)
        layout.toggleZoom(2)
        #expect(layout.frames(for: before, screens: [left]) == before)
    }

    /// The minimums can't all fit on the screen, so windows overlap but stay on it.
    @Test mutating func windowsThatNeedTooMuchOverlapOnTheScreen() {
        let before = threeWindows()
        layout.minimums = [1: Size(width: 1200, height: 0), 2: Size(width: 1000, height: 800), 3: Size(width: 0, height: 700)]
        let places = update(screens: [left], windows: [window(1), window(2), window(3)])
        let frames = layout.frames(for: places, screens: [left])
        let area = Rect(x: 4, y: 40, width: 1792, height: 1125)
        for (id, frame) in frames {
            #expect(frame.width >= layout.minimums[id]!.width && frame.height >= layout.minimums[id]!.height)
            #expect(frame.x >= area.x && frame.y >= area.y && frame.x + frame.width <= 1796 && frame.y + frame.height <= 1165)
        }
        // Nothing changes when it is done again, or when the minimums are gone.
        #expect(layout.frames(for: update(screens: [left], windows: [window(1), window(2), window(3)]), screens: [left]) == frames)
        layout.minimums = [:]
        #expect(update(screens: [left], windows: [window(1), window(2), window(3)]) == before)
    }

    @Test mutating func anUpdateNamesTheTabThatWasReplaced() {
        _ = update(screens: [left], windows: [window(1)])
        _ = update(screens: [left], windows: [window(2)], spaces: [1: []])
        #expect(layout.tabsBefore == [2: 1])
        _ = update(screens: [left], windows: [window(2)], spaces: [1: []])
        #expect(layout.tabsBefore.isEmpty)
    }

    @Test mutating func anotherTabNeedsTheSameSpace() {
        layout.minimums = [1: Size(width: 1200, height: 0)]
        let before = update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        #expect(before[1]!.width == 1200)
        let after = update(screens: [left], windows: [window(3, x: 10), window(2, x: 900)])
        #expect(after == [3: before[1]!, 2: before[2]!])
        #expect(layout.tabsBefore == [3: 1])
    }

    @Test mutating func zoomFollowsTabsAndEndsWithTheWindow() {
        _ = update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        layout.toggleZoom(1)
        _ = update(screens: [left], windows: [window(3, x: 10), window(2, x: 900)])
        #expect(layout.isZoomed(3) && !layout.isZoomed(1))
        _ = update(screens: [left], windows: [window(2, x: 900)])
        #expect(!layout.isZoomed(3))
        layout.toggleZoom(99)
        #expect(!layout.isZoomed(99))
    }

    /// Every tab is a window of its own, and only the selected one is on screen.
    @Test mutating func anotherTabTakesThePlaceOfTheOneBefore() {
        _ = update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        _ = update(screens: [left], windows: [window(3, x: 10), window(2, x: 900)])
        #expect(layout.trees[one]?.windows == [3, 2])
    }

    @Test mutating func aTabThatIsDraggedOutGetsAPlaceUntilItIsMergedAgain() {
        let other = window(2, x: 900)
        let before = update(screens: [left], windows: [window(1, x: 10), other])
        _ = update(screens: [left], windows: [window(3, x: 40), window(1, x: 10), other])
        #expect(layout.trees[one]?.windows == [1, 3, 2])
        #expect(update(screens: [left], windows: [window(1, x: 10), other]) == before)
    }

    @Test mutating func eachScreenHasItsOwnTree() {
        let frames = update(screens: [left, right], windows: [window(1), window(2, x: 2000)])
        #expect(layout.trees[one]?.windows == [1])
        #expect(frames[2] == Rect(x: 1804, y: 4, width: 992, height: 1992))
    }

    @Test mutating func aWindowBehindTheDockOrPastTheEdgeStaysOnTheNearestScreen() {
        var behindDock = window(1, x: 2000)
        behindDock.frame.y = 2020
        _ = update(screens: [left, right], windows: [behindDock, window(2, x: 9000)])
        #expect(layout.trees[two]?.windows == [1, 2])
        #expect(layout.trees[one] == nil)
    }

    @Test mutating func windowsOfARemovedScreenMoveToAnother() {
        _ = update(screens: [left, right], windows: [window(1), window(2, x: 2000)])
        _ = update(screens: [left], windows: [window(1), window(2, x: 2000)])
        #expect(layout.trees[one]?.windows == [1, 2])
        #expect(layout.trees[two] == nil)
    }

    @Test mutating func aClosedWindowLeavesNoHole() {
        _ = update(screens: [left], windows: [window(1), window(2)])
        #expect(update(screens: [left], windows: [window(2)]) == [2: Rect(x: 4, y: 40, width: 1792, height: 1125)])
        #expect(update(screens: [left], windows: []).isEmpty)
    }

    @Test mutating func aDesktopKeepsItsLayoutWhileAnotherIsShowing() {
        let spaces: [WindowID: Set<SpaceID>] = [1: [10], 2: [10], 3: [10], 4: [11]]
        _ = update(screens: [left], windows: [window(1), window(2)], spaces: spaces)
        // 2 is in front, so 3 shares its place.
        let before = update(screens: [left], windows: [window(3), window(2), window(1)], spaces: spaces)
        #expect(update(screens: [showing(11)], windows: [window(4)], spaces: spaces).keys.sorted() == [4])
        #expect(update(screens: [showing(nil)], windows: [window(9)], spaces: spaces.merging([9: [77]]) { $1 }).isEmpty)
        #expect(update(screens: [left], windows: [window(1), window(2), window(3)], spaces: spaces) == before)
    }

    @Test mutating func aWindowThatMovedToAnotherDesktopJoinsTheLayoutThere() {
        _ = update(screens: [left], windows: [window(1), window(2)], spaces: [1: [10], 2: [10]])
        let frames = update(
            screens: [showing(11)], windows: [window(2), window(3)], spaces: [1: [10], 2: [11], 3: [11]])
        #expect(frames.keys.sorted() == [2, 3])
        #expect(layout.trees[one]?.windows == [1])
    }

    @Test mutating func aWindowClosedOnAnotherDesktopLeavesItsLayout() {
        _ = update(screens: [left], windows: [window(1), window(2)])
        _ = update(screens: [showing(11)], windows: [], spaces: [1: [10]])
        #expect(layout.windows == [1])
    }

    /// Two windows of one app can have the same frame on different desktops without being tabs.
    @Test mutating func aSimilarWindowOnAnotherDesktopIsNotATab() {
        _ = update(screens: [left], windows: [window(1)], spaces: [1: [10]])
        _ = update(screens: [showing(11)], windows: [window(2)], spaces: [1: [10], 2: [11]])
        #expect(layout.trees[one]?.windows == [1])
    }

    /// There can be no screen for a moment, for example while displays are asleep.
    @Test mutating func layoutsAreKeptWhileThereIsNoScreen() {
        _ = update(screens: [left], windows: [window(1), window(2)])
        let before = update(screens: [left], windows: [window(3), window(1), window(2)])
        #expect(layout.update(screens: [], windows: [], spaces: [:]).isEmpty)
        #expect(update(screens: [left], windows: [window(1), window(2), window(3)]) == before)
    }

    @Test mutating func aTabThatChangedWhileAnotherDesktopWasShowingKeepsThePlace() {
        _ = update(screens: [left], windows: [window(1, x: 10), window(2, x: 900)])
        for _ in 1...2 {
            _ = update(screens: [showing(11)], windows: [window(4)], spaces: [1: [10], 2: [10], 4: [11]])
        }
        _ = update(screens: [left], windows: [window(2, x: 900), window(3, x: 10)], spaces: [1: []])
        #expect(layout.trees[one]?.windows == [3, 2])
    }

    @Test mutating func aDesktopWithoutWindowsIsNewWhileAnotherScreenHasSome() {
        _ = update(screens: [left, right], windows: [window(1)])
        #expect(layout.hasWindows(on: 10))
        #expect(!layout.hasWindows(on: 20))
    }

    @Test mutating func aFullScreenWindowComesBackToItsPlace() {
        let spaces: [WindowID: Set<SpaceID>] = [1: [10], 2: [10], 3: [10]]
        let three = [window(1, x: 10), window(2, x: 500), window(3, x: 900)]
        let before = update(screens: [left], windows: three, spaces: spaces)
        #expect(update(screens: [showing(nil)], windows: [three[0]], spaces: spaces.merging([1: []]) { $1 }).isEmpty)
        #expect(update(screens: [left], windows: three, spaces: spaces) == before)
    }
}
