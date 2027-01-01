import Testing

@testable import SkarvCore

struct WindowTableTests {
    var table = WindowTable()
    let normal = WindowTraits(isStandard: true, isResizable: true)

    private func window(_ id: WindowID, app: AppID = 1, onScreen: Bool = true) -> ListedWindow {
        ListedWindow(
            id: id, app: app, appName: "App \(app)", frame: Rect(x: 0, y: 0, width: 100, height: 100), isOnScreen: onScreen)
    }

    private mutating func nextCheck(after time: Double) -> Double? { table.nextCheck(after: time) }

    @Test mutating func asksEachAppAboutItsWindowsOnScreen() {
        table.update([window(1), window(2), window(3, app: 2), window(4, onScreen: false)])
        #expect(table.windowsToAskAbout(at: 0) == [1: [1, 2], 2: [3]])
    }

    @Test mutating func asksAgainUntilTheWindowIsControlled() {
        table.update([window(1)])
        #expect(!table.windowsToAskAbout(at: 0).isEmpty)
        #expect(table.windowsToAskAbout(at: 0.1).isEmpty)
        #expect(!table.windowsToAskAbout(at: 0.25).isEmpty)
        table.gainedControl(of: [1: normal])
        // A new window can change what it says about itself, so it is asked again for a moment.
        #expect(table.windowsToAskAbout(at: 1) == [1: [1]])
        #expect(table.windowsToAskAbout(at: 1.75).isEmpty)
        #expect(table.windowsToAskAbout(at: 10).isEmpty)
        #expect(table.uncontrolled.isEmpty)
    }

    @Test mutating func asksAgainAfterALateFirstAnswer() {
        table.update([window(1)])
        #expect(!table.windowsToAskAbout(at: 0).isEmpty)
        #expect(!table.windowsToAskAbout(at: 5).isEmpty)
        table.gainedControl(of: [1: normal])
        #expect(table.windowsToAskAbout(at: 5.25) == [1: [1]])
        #expect(table.windowsToAskAbout(at: 6.5).isEmpty)
    }

    @Test mutating func finishesAskingAgainWhenAWindowIsBackOnScreen() {
        table.update([window(1)])
        #expect(!table.windowsToAskAbout(at: 0).isEmpty)
        table.gainedControl(of: [1: normal])
        table.update([window(1, onScreen: false)])
        for time in stride(from: 0.25, through: 5, by: 0.25) { #expect(table.windowsToAskAbout(at: time).isEmpty) }
        table.update([window(1)])
        #expect(table.windowsToAskAbout(at: 5.25) == [1: [1]])
        #expect(table.windowsToAskAbout(at: 6.5).isEmpty)
    }

    @Test mutating func aWindowIsKnownAsSoonAsItsAppReportsIt() {
        table.update([window(1)])
        var reads = 0
        let list = [window(1), window(2), window(3)]
        table.gainedControl(of: [2: normal, 3: normal]) {
            reads += 1
            return list
        }
        #expect(reads == 1)
        #expect(table.controlled == [2: normal, 3: normal])
        #expect(table.controlledOnScreen.map(\.id) == [2, 3])
    }

    @Test mutating func readsNoListForAKnownWindow() {
        table.update([window(1)])
        var reads = 0
        table.gainedControl(of: [1: normal]) {
            reads += 1
            return []
        }
        #expect(reads == 0)
        #expect(table.controlled == [1: normal])
    }

    /// The timer finds it later.
    @Test mutating func aWindowThatMacOSDoesNotListYetIsLeftOut() {
        table.update([window(1)])
        let list = [window(1)]
        table.gainedControl(of: [1: normal, 2: normal]) { list }
        #expect(table.controlled == [1: normal])
        // Without a list the windows from before stay.
        table.gainedControl(of: [2: normal]) { nil }
        #expect(table.listed.keys.sorted() == [1])
        #expect(table.controlled == [1: normal])
    }

    @Test mutating func looksAgainSoonUntilAReportedWindowIsOnScreen() {
        table.update([window(1), window(2, onScreen: false)])
        #expect(nextCheck(after: 1) == nil)
        table.gainedControl(of: [1: normal, 2: normal])
        #expect(nextCheck(after: 1) == 1 + WindowTable.arrivalStep)
        #expect(nextCheck(after: 2) == 2 + WindowTable.arrivalStep)
        table.update([window(1), window(2)])
        #expect(nextCheck(after: 3) == nil)
        // It was minimized later, which is no arrival.
        table.update([window(1), window(2, onScreen: false)])
        table.gainedControl(of: [2: normal])
        #expect(nextCheck(after: 4) == nil)
    }

    /// Apps can make windows that they don't show.
    @Test mutating func givesUpOnAReportedWindowThatStaysHidden() {
        table.update([window(1, onScreen: false)])
        table.gainedControl(of: [1: normal])
        var checks = 0
        while checks < 100, nextCheck(after: 1) != nil { checks += 1 }
        #expect(checks == WindowTable.arrivalChecks)
    }

    @Test mutating func asksLessOftenAfterAWhileButNeverStops() {
        table.update([window(1)])
        let attempts = stride(from: 0.0, to: 3600, by: 0.25).filter { !table.windowsToAskAbout(at: $0).isEmpty }
        #expect(attempts.count > 800 && attempts.count < 1000)
        #expect(attempts.last! > 3590)
    }

    @Test mutating func aFailureKeepsTheWindowsThatAreControlled() {
        table.update([window(1), window(2)])
        table.gainedControl(of: [1: normal])
        table.failed([1, 2], .timedOut)
        #expect(Set(table.controlled.keys) == [1])
        #expect(table.uncontrolled.map(\.window.id) == [2])
        #expect(table.uncontrolled.first?.failure == .timedOut)
    }

    @Test mutating func forgetsAWindowOnlyWhenTheSystemDoes() {
        table.update([window(1), window(2)])
        table.gainedControl(of: [1: normal, 2: normal])
        table.update([window(1, onScreen: false)])
        #expect(Set(table.controlled.keys) == [1])
        #expect(table.controlledOnScreen.isEmpty)
        table.gainedControl(of: [2: normal])
        #expect(Set(table.controlled.keys) == [1])
    }

    private mutating func closes(_ window: WindowID, at time: Double = 0) -> Bool { table.closes(window, at: time) }

    @Test mutating func aClosingWindowIsNoLongerOnScreen() {
        table.update([window(1), window(2)])
        table.gainedControl(of: [1: normal, 2: normal])
        #expect(closes(1))
        #expect(table.controlledOnScreen.map(\.id) == [2])
        // macOS still shows it while it fades.
        table.update([window(1), window(2)])
        #expect(table.controlledOnScreen.map(\.id) == [2])
        #expect(table.listed[1]?.isOnScreen == false)
        #expect(table.isClosing(1))
        table.update([window(2)])
        #expect(!table.isClosing(1))
    }

    /// Nothing changes for these, so there is nothing to arrange.
    @Test mutating func ignoresAClosingWindowThatIsNotOnScreen() {
        table.update([window(1, onScreen: false)])
        #expect(!closes(1))
        #expect(!closes(2))
        #expect(!table.isClosing(1) && !table.isClosing(2))
    }

    /// The app was wrong. An open window must not stay out of the layout.
    @Test mutating func aWindowThatStaysOnScreenIsBackAfterAWhile() {
        table.update([window(1)])
        table.gainedControl(of: [1: normal])
        #expect(closes(1, at: 10))
        table.endClosing(at: 10 + WindowTable.closingTime - 0.01)
        table.update([window(1)])
        #expect(table.controlledOnScreen.isEmpty)
        table.endClosing(at: 10 + WindowTable.closingTime)
        table.update([window(1)])
        #expect(table.controlledOnScreen.map(\.id) == [1])
    }

    /// An app can keep a closed window and show it again.
    @Test mutating func aClosedWindowCanComeBackRightAfterItWasGone() {
        table.update([window(1)])
        table.gainedControl(of: [1: normal])
        #expect(closes(1))
        table.update([window(1, onScreen: false)])
        #expect(!table.isClosing(1))
        table.update([window(1)])
        #expect(table.controlledOnScreen.map(\.id) == [1])
    }

    @Test mutating func aClosingTabHasAHiddenWindowInTheSamePlace() {
        table.update([window(1), window(2, onScreen: false), window(3, app: 2)])
        #expect(closes(1))
        #expect(closes(3))
        #expect(table.isClosingTab(1))
        #expect(!table.isClosingTab(3))
        // Two windows that close together aren't each other's next tab.
        table.update([window(4), window(5)])
        #expect(closes(4))
        #expect(closes(5))
        #expect(!table.isClosingTab(4) && !table.isClosingTab(5))
        #expect(!table.isClosingTab(6))
    }
}
