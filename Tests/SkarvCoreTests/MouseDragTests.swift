import Testing

@testable import SkarvCore

struct MouseFilterTests {
    private let a = Point(x: 10, y: 10)
    private let b = Point(x: 50, y: 60)

    private func expect(
        _ actual: (isTaken: Bool, event: MouseFilter.Event?), _ isTaken: Bool, _ event: MouseFilter.Event?,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(actual.isTaken == isTaken, sourceLocation: sourceLocation)
        #expect(actual.event == event, sourceLocation: sourceLocation)
    }

    @Test func clicksWithoutFnAreNeverTaken() {
        var filter = MouseFilter()
        for button in [MouseButton.left, .right] {
            let pressed = filter.pressed(button, at: a, action: nil) {
                Issue.record("The window doesn't matter")
                return 1
            }
            expect(pressed, false, nil)
            expect(filter.dragged(button, to: b), false, nil)
            expect(filter.released(button, at: b), false, nil)
        }
    }

    @Test func clicksWithFnBesideAWindowAreNotTaken() {
        var filter = MouseFilter()
        expect(filter.pressed(.left, at: a, action: .move) { nil }, false, nil)
        expect(filter.dragged(.left, to: b), false, nil)
        expect(filter.released(.left, at: b), false, nil)
    }

    @Test func theWholeDragIsTaken() {
        var filter = MouseFilter()
        expect(filter.pressed(.right, at: a, action: .resize) { 7 }, true, .began(7, .resize, a))
        expect(filter.dragged(.right, to: b), true, .moved(b))
        expect(filter.released(.right, at: b), true, .ended(b))
        expect(filter.pressed(.right, at: a, action: nil) { 7 }, false, nil)
    }

    @Test func theOtherButtonDoesNothingDuringADrag() {
        var filter = MouseFilter()
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        expect(filter.pressed(.right, at: a, action: .resize) { 8 }, true, nil)
        expect(filter.dragged(.right, to: b), true, nil)
        expect(filter.released(.left, at: b), true, .ended(b))
        // The app never saw this button go down.
        expect(filter.released(.right, at: b), true, nil)
    }

    @Test func theOtherButtonAlsoDoesNothingAfterFnWasReleased() {
        var filter = MouseFilter()
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        expect(filter.pressed(.right, at: a, action: nil) { 8 }, true, nil)
        expect(filter.released(.right, at: b), true, nil)
        expect(filter.released(.left, at: b), true, .ended(b))
    }

    /// The release can go to another user's session.
    @Test func aDragWithoutAReleaseEndsAtTheNextClick() {
        var filter = MouseFilter()
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        _ = filter.dragged(.left, to: b)
        expect(filter.pressed(.left, at: a, action: nil) { 7 }, false, .ended(b))
        expect(filter.dragged(.left, to: b), false, nil)
        expect(filter.released(.left, at: b), false, nil)
    }

    @Test func aLostReleaseOfTheOtherButtonDoesNotAffectItsNextClick() {
        var filter = MouseFilter()
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        _ = filter.pressed(.right, at: a, action: nil) { 7 }
        _ = filter.released(.left, at: b)
        expect(filter.pressed(.right, at: a, action: nil) { 7 }, false, nil)
        expect(filter.dragged(.right, to: b), false, nil)
        expect(filter.released(.right, at: b), false, nil)
    }

    @Test func escapeEndsTheDragButTheAppStillSeesNothing() {
        var filter = MouseFilter()
        var isCancelled = filter.cancel()
        #expect(!isCancelled)
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        isCancelled = filter.cancel()
        #expect(isCancelled)
        expect(filter.dragged(.left, to: b), true, nil)
        expect(filter.released(.left, at: b), true, nil)
        expect(filter.pressed(.left, at: a, action: nil) { 7 }, false, nil)
    }

    @Test func aResetTellsIfADragWasGoingOn() {
        var filter = MouseFilter()
        var wasDragging = filter.reset()
        #expect(!wasDragging)
        _ = filter.pressed(.left, at: a, action: .move) { 7 }
        wasDragging = filter.reset()
        #expect(wasDragging)
        expect(filter.released(.left, at: b), false, nil)
    }
}

struct MouseActionTests {
    @Test func onlyFnWithOrWithoutShiftIsForSkarv() {
        #expect(MouseAction(.left, fn: true, shift: false, others: false) == .move)
        #expect(MouseAction(.right, fn: true, shift: false, others: false) == .resize)
        #expect(MouseAction(.left, fn: true, shift: true, others: false) == .resize)
        #expect(MouseAction(.right, fn: true, shift: true, others: false) == .resize)
        for button in [MouseButton.left, .right] {
            for shift in [false, true] {
                #expect(MouseAction(button, fn: false, shift: shift, others: false) == nil)
                #expect(MouseAction(button, fn: true, shift: shift, others: true) == nil)
            }
        }
    }
}

struct CornerTests {
    private let frame = Rect(x: 100, y: 100, width: 400, height: 300)
    private let smallest = Size(width: 150, height: 100)

    private func moved(from start: Point, by change: Point) -> Rect {
        frame.moving(Corner(of: frame, nearestTo: start), by: change, minimum: smallest)
    }

    @Test func theNearestCornerMoves() {
        let change = Point(x: 20, y: 30)
        #expect(moved(from: Point(x: 480, y: 390), by: change) == Rect(x: 100, y: 100, width: 420, height: 330))
        #expect(moved(from: Point(x: 110, y: 110), by: change) == Rect(x: 120, y: 130, width: 380, height: 270))
        #expect(moved(from: Point(x: 480, y: 110), by: change) == Rect(x: 100, y: 130, width: 420, height: 270))
        #expect(moved(from: Point(x: 110, y: 390), by: change) == Rect(x: 120, y: 100, width: 380, height: 330))
    }

    @Test func theOppositeCornerStaysAtTheSmallestSize() {
        #expect(moved(from: Point(x: 110, y: 110), by: Point(x: 900, y: 900)) == Rect(x: 350, y: 300, width: 150, height: 100))
        #expect(moved(from: Point(x: 480, y: 390), by: Point(x: -900, y: -900)) == Rect(x: 100, y: 100, width: 150, height: 100))
    }
}

/// 1 on the left, 2 in the middle, 3 on the right.
struct EdgeTests {
    private let area = Rect(x: 0, y: 0, width: 1204, height: 604)
    private let limits = SizeLimits(gap: 4)
    private let tree: LayoutTree = {
        var tree = LayoutTree()
        tree.root = .split(
            .sideBySide, ratio: 0.5, first: .window(1),
            second: .split(.sideBySide, ratio: 0.5, first: .window(2), second: .window(3)))
        return tree
    }()

    private func widths(_ window: WindowID, _ side: Direction, to positions: Double...) -> [WindowID: Double] {
        var tree = tree
        for position in positions { tree.moveEdge(side, of: window, to: position, in: area, limits: limits, current: limits) }
        return tree.frames(in: area, gap: 4).mapValues(\.width)
    }

    /// The shortcuts move the closest split, but the mouse moves the edge that it holds.
    @Test func theEdgeOnThatSideMoves() {
        #expect(widths(2, .east, to: 1000) == [1: 600, 2: 396, 3: 200])
        #expect(widths(2, .west, to: 504) == [1: 500, 2: 348, 3: 348])
        #expect(widths(3, .west, to: 1000) == [1: 600, 2: 392, 3: 204])
    }

    @Test func anEdgeOfTheScreenStays() {
        let before = tree.frames(in: area, gap: 4).mapValues(\.width)
        #expect(widths(1, .west, to: 50) == before)
        #expect(widths(3, .east, to: 1000) == before)
        #expect(widths(1, .south, to: 300) == before)
    }

    @Test func theEdgeFollowsThePointerBackFromALimit() {
        #expect(widths(1, .east, to: 5000)[1] == 996)
        #expect(widths(1, .east, to: 5000, 700)[1] == 700)
    }
}
