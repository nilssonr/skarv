import Testing

@testable import SkarvCore

struct DesktopSwitchTests {
    var desktop = DesktopSwitch()

    /// Desktops 1 and 2 are known. One window is on each of `windows`.
    private mutating func update(showing: SpaceID, windows: [SpaceID] = [], at time: Double) {
        desktop.update(showing: [showing], known: [1, 2], windows: windows.map { [$0] }, at: time)
    }

    @Test mutating func isSettledAfterTheWaitAndNotBefore() {
        update(showing: 1, at: 0)
        #expect(!desktop.isSettled(at: 0))
        #expect(!desktop.isSettled(at: 0.29))
        #expect(desktop.isSettled(at: 0.3))
        #expect(desktop.showing == [1])
    }

    @Test mutating func saysWhenTheWaitEnds() {
        #expect(desktop.nextCheck(after: 0) == nil)
        update(showing: 1, at: 1)
        let end = desktop.nextCheck(after: 1)
        #expect(end == 1.3)
        #expect(desktop.nextCheck(after: 1.25) == end)
        #expect(desktop.nextCheck(after: 1.5) == nil)
    }

    @Test mutating func aSwitchStartsTheWaitAgain() {
        update(showing: 1, at: 0)
        update(showing: 1, windows: [1], at: 1)
        #expect(desktop.isSettled(at: 1))
        update(showing: 2, windows: [2], at: 2)
        #expect(!desktop.isSettled(at: 2.25))
        #expect(desktop.isSettled(at: 2.5))
        #expect(desktop.showing == [2])
    }

    /// As during the animation and in Mission Control.
    @Test mutating func windowsOfAnotherDesktopKeepItWaiting() {
        update(showing: 1, at: 0)
        for time in [0.25, 0.5, 0.75] {
            update(showing: 1, windows: [1, 2], at: time)
            #expect(!desktop.isSettled(at: time))
        }
        update(showing: 1, windows: [1], at: 1)
        #expect(!desktop.isSettled(at: 1))
        #expect(desktop.isSettled(at: 1.25))
    }

    @Test mutating func windowsOnUnknownSpacesSayNothing() {
        update(showing: 1, at: 0)
        update(showing: 1, windows: [1, 99], at: 1)
        #expect(desktop.isSettled(at: 1))
    }

    @Test mutating func aWindowOnBothDesktopsIsNoSwitch() {
        update(showing: 1, at: 0)
        desktop.update(showing: [1], known: [1, 2], windows: [[1, 2], []], at: 1)
        #expect(desktop.isSettled(at: 1))
    }
}
