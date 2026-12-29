import Testing

@testable import SkarvCore

struct DirectionTests {
    let area = Rect(x: 0, y: 0, width: 1204, height: 804)
    /// 1 on the left, 2 above 3 on the right.
    var tree: LayoutTree {
        var tree = LayoutTree()
        for (id, neighbor) in [(1, nil), (2, 1), (3, 2)] as [(WindowID, WindowID?)] {
            tree.insert(id, beside: neighbor, in: area, gap: 4)
        }
        return tree
    }

    private func neighbor(_ window: WindowID, _ direction: Direction, recent: [WindowID] = []) -> WindowID? {
        direction.neighbor(of: window, in: tree.frames(in: area, gap: 4), recent: recent)
    }

    @Test func findsTheWindowInEachDirection() {
        #expect(neighbor(2, .west) == 1)
        #expect(neighbor(3, .west) == 1)
        #expect(neighbor(2, .south) == 3)
        #expect(neighbor(3, .north) == 2)
    }

    @Test func theMostRecentWinsWhenSeveralAreEquallyNear() {
        #expect(neighbor(1, .east, recent: [1, 3, 2]) == 3)
        #expect(neighbor(1, .east, recent: [1, 2, 3]) == 2)
    }

    @Test func thereIsNothingPastTheEdge() {
        #expect(neighbor(1, .west) == nil)
        #expect(neighbor(1, .north) == nil)
        #expect(neighbor(2, .east) == nil)
        #expect(neighbor(3, .south) == nil)
        #expect(neighbor(9, .west) == nil)
    }

    @Test func aWindowThatIsWiderThanItsPlaceIsStillFound() {
        // An app with a minimum width covers the gap and a little more.
        let frames: [WindowID: Rect] = [
            1: Rect(x: 0, y: 0, width: 604.5, height: 800), 2: Rect(x: 604, y: 0, width: 600, height: 800),
        ]
        #expect(Direction.east.neighbor(of: 1, in: frames, recent: []) == 2)
    }

    @Test func warpingToTheOnlyNeighborChangesPlaces() {
        let two = LayoutTree([1, 2], in: area, gap: 4)
        var warped = two
        warped.warp(2, .west, to: 1, in: area, gap: 4)
        #expect(warped.windows == [2, 1])
        warped = two
        warped.warp(1, .east, to: 2, in: area, gap: 4)
        #expect(warped.windows == [2, 1])
    }

    @Test func warpingSplitsTheTarget() {
        // 3 leaves the right side, so 2 fills it. 1 is tall, and 3 was in the lower half.
        var warped = tree
        warped.warp(3, .west, to: 1, in: area, gap: 4)
        #expect(warped.windows == [1, 3, 2])
        #expect(warped.frames(in: area, gap: 4)[3] == Rect(x: 0, y: 404, width: 600, height: 400))
        // 2 was in the upper half.
        warped = tree
        warped.warp(2, .west, to: 1, in: area, gap: 4)
        #expect(warped.windows == [2, 1, 3])
    }

    @Test func warpingToItselfOrToAnUnknownWindowChangesNothing() {
        var same = tree
        same.warp(1, .east, to: 1, in: area, gap: 4)
        same.warp(1, .east, to: 9, in: area, gap: 4)
        same.warp(9, .east, to: 1, in: area, gap: 4)
        #expect(same == tree)
    }
}
