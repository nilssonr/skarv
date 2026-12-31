import Testing

@testable import SkarvCore

struct RefusalsTests {
    var refusals = Refusals()
    let place = Rect(x: 0, y: 0, width: 400, height: 300)

    private func frame(_ width: Double, _ height: Double = 300) -> Rect { Rect(x: 0, y: 0, width: width, height: height) }

    private func listed(_ id: WindowID, _ frame: Rect, onScreen: Bool = true) -> [WindowID: ListedWindow] {
        [id: ListedWindow(id: id, app: 1, appName: "App", frame: frame, isOnScreen: onScreen)]
    }

    private mutating func refuse(_ chosen: Rect, by window: WindowID = 1, target: Rect? = nil, at time: Double) -> Bool {
        refusals.refused(window, place: place, chosen: chosen, target: target ?? place, at: time)
    }

    private mutating func confirm(_ listed: [WindowID: ListedWindow], at time: Double) {
        refusals.confirm(listed: listed, targets: [1: place], listedAt: time)
    }

    @Test mutating func aSizeCountsOnlyAfterItStayed() {
        #expect(!refuse(frame(600), at: 0))
        confirm(listed(1, frame(600)), at: 0.24)
        #expect(refusals.sizes.isEmpty)
        confirm(listed(1, frame(600)), at: 0.25)
        // Only the width was refused.
        #expect(refusals.sizes == [1: Size(width: 600, height: 0)])
    }

    @Test mutating func saysWhenTheNextSizeCanBeConfirmed() {
        #expect(refusals.nextCheck(after: 0) == nil)
        #expect(!refuse(frame(600), at: 1))
        #expect(!refuse(frame(600), by: 2, at: 1.125))
        #expect(refusals.nextCheck(after: 1) == 1.25)
        #expect(refusals.nextCheck(after: 1.25) == 1.375)
        // An overdue one must not ask for a check over and over.
        #expect(refusals.nextCheck(after: 2) == nil)
        confirm(listed(1, frame(600)), at: 2)
        #expect(refusals.sizes[1]?.width == 600)
        #expect(refusals.nextCheck(after: 1) == nil)
    }

    @Test mutating func aSlowAppIsNotMistakenForARefusal() {
        #expect(!refuse(frame(600), at: 0))
        confirm(listed(1, place), at: 0.25)
        confirm(listed(1, place), at: 1)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func anotherSizeThatIsTooLargeMustStayToo() {
        #expect(!refuse(frame(800), at: 0))
        confirm(listed(1, frame(600)), at: 0.25)
        #expect(refusals.sizes.isEmpty)
        confirm(listed(1, frame(600)), at: 0.5)
        #expect(refusals.sizes == [1: Size(width: 600, height: 0)])
    }

    @Test(arguments: [0.5, 30]) mutating func smallDifferencesAreNoLimit(difference: Double) {
        let chosen = frame(400 + difference, 300 + difference)
        #expect(!refuse(chosen, at: 0))
        confirm(listed(1, chosen), at: 0.25)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func aHiddenWindowIsConfirmedWhenItIsBack() {
        #expect(!refuse(frame(600), at: 0))
        confirm(listed(1, frame(600), onScreen: false), at: 0.5)
        #expect(refusals.sizes.isEmpty)
        confirm(listed(1, frame(600)), at: 5)
        #expect(refusals.sizes[1]?.width == 600)
    }

    @Test mutating func anAnswerAboutAnOldPlaceSaysNothing() {
        #expect(!refuse(frame(600), target: frame(500), at: 0))
        confirm(listed(1, frame(600)), at: 0.25)
        #expect(refusals.sizes.isEmpty)
        // The place can also change during the wait.
        #expect(!refuse(frame(600), at: 1))
        refusals.confirm(listed: listed(1, frame(600)), targets: [1: frame(500)], listedAt: 1.25)
        confirm(listed(1, frame(600)), at: 1.5)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func aSizeCountsAtOnceDuringAResizeAndIsAskedAgainAtTheNext() {
        refusals.resizes(2, at: 0)
        #expect(refuse(frame(600), at: 1))
        #expect(refusals.sizes[1]?.width == 600)
        refusals.resizes(2, at: 1.5)
        #expect(refusals.sizes[1]?.width == 600)
        refusals.resizes(2, at: 4)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func aNewDragAsksAgainRightAway() {
        refusals.resizes(2, at: 0)
        #expect(refuse(frame(600), at: 0.1))
        refusals.endResize()
        refusals.resizes(2, at: 0.2)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func aConfirmedSizeIsOnlyAskedAgainWhenThatWindowIsResized() {
        #expect(!refuse(frame(600), at: 0))
        confirm(listed(1, frame(600)), at: 0.25)
        refusals.resizes(2, at: 10)
        #expect(refusals.sizes[1]?.width == 600)
        refusals.resizes(1, at: 20)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func aNewTabTakesOverTheSizeOfAClosedOne() {
        refusals.resizes(2, at: 0)
        #expect(refuse(frame(600), at: 0.1))
        confirm(listed(3, frame(600)), at: 1)
        #expect(refusals.sizes.isEmpty)
        refusals.follow(tabsBefore: [3: 1])
        #expect(refusals.sizes[3]?.width == 600)
        // It is still a hasty one.
        refusals.resizes(2, at: 10)
        #expect(refusals.sizes.isEmpty)
    }

    @Test mutating func closedWindowsAndWaitingAnswersCanBeForgotten() {
        #expect(!refuse(frame(600), at: 0))
        refusals.forgetUnconfirmed()
        confirm(listed(1, frame(600)), at: 0.25)
        #expect(refusals.sizes.isEmpty)
        #expect(!refuse(frame(600), at: 1))
        confirm([:], at: 1.25)
        confirm(listed(1, frame(600)), at: 1.5)
        #expect(refusals.sizes.isEmpty)
    }
}
