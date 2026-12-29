import Testing

@testable import SkarvCore

struct LayoutTreeTests {
    let area = Rect(x: 4, y: 40, width: 1792, height: 1125)

    private func tree(_ steps: (WindowID, beside: WindowID?)...) -> LayoutTree {
        var tree = LayoutTree()
        for (window, neighbor) in steps { tree.insert(window, beside: neighbor, in: area, gap: 4) }
        return tree
    }

    @Test func oneWindowFillsTheArea() {
        #expect(tree((1, nil)).frames(in: area, gap: 4) == [1: area])
    }

    @Test func aNewWindowTakesTheSecondHalfOfItsNeighbor() {
        let frames = tree((1, nil), (2, 1), (3, 2)).frames(in: area, gap: 4)
        #expect(frames[1] == Rect(x: 4, y: 40, width: 894, height: 1125))
        // The right half is taller than it is wide, so it is split top and bottom.
        #expect(frames[2] == Rect(x: 902, y: 40, width: 894, height: 561))
        #expect(frames[3] == Rect(x: 902, y: 605, width: 894, height: 560))
    }

    @Test func withoutANeighborTheLargestPlaceIsShared() {
        #expect(tree((1, nil), (2, 1), (3, 2), (4, nil)).windows == [1, 4, 2, 3])
        #expect(tree((1, nil), (2, 1), (3, 2), (4, 99)).windows == [1, 4, 2, 3])
    }

    @Test func theSameWindowIsAddedOnlyOnce() {
        #expect(tree((1, nil), (2, 1), (2, 1), (1, nil)).windows == [1, 2])
    }

    @Test func removingGivesTheSpaceToTheOtherSide() {
        var tree = tree((1, nil), (2, 1), (3, 2))
        tree.remove(1)
        #expect(
            tree.frames(in: area, gap: 4) == [
                2: Rect(x: 4, y: 40, width: 1792, height: 561), 3: Rect(x: 4, y: 605, width: 1792, height: 560),
            ])
        tree.remove(99)
        #expect(tree.windows == [2, 3])
        tree.remove(2)
        tree.remove(3)
        #expect(tree == LayoutTree())
    }

    @Test func aLayoutIsUnchangedAfterAddingAndRemovingAWindow() {
        let before = tree((1, nil), (2, 1), (3, 2))
        for neighbor: WindowID in [1, 2, 3] {
            var after = before
            after.insert(4, beside: neighbor, in: area, gap: 4)
            after.remove(4)
            #expect(after == before)
        }
    }

    /// Adds and removes windows at random. At every step the places must fill the area without overlap.
    @Test(arguments: 1...20 as ClosedRange<UInt64>)
    func placesNeverOverlapAndFillTheArea(seed: UInt64) {
        var random = SmallGenerator(state: seed)
        var tree = LayoutTree()
        var present: [WindowID] = []
        for next in 1...60 as ClosedRange<WindowID> {
            if present.count > 1, Bool.random(using: &random) {
                tree.remove(present.remove(at: .random(in: present.indices, using: &random)))
            }
            tree.insert(next, beside: present.randomElement(using: &random), in: area, gap: 0)
            present.append(next)

            let frames = tree.frames(in: area, gap: 0)
            #expect(Set(frames.keys) == Set(present))
            #expect(frames.values.reduce(0) { $0 + $1.surface } == area.surface)
            let places = Array(frames.values)
            for i in places.indices { for j in places.indices where j > i { #expect(!places[i].overlaps(places[j])) } }
        }
    }

    @Test func aVerySmallScreenGivesNoNegativeSizes() {
        var tree = LayoutTree()
        let small = Rect(x: 0, y: 0, width: 30, height: 20)
        for id in 1...40 as ClosedRange<WindowID> { tree.insert(id, beside: id - 1, in: small, gap: 4) }
        let frames = tree.frames(in: small, gap: 4)
        #expect(frames.count == 40)
        #expect(frames.values.allSatisfy { $0.width >= 0 && $0.height >= 0 })
    }

    @Test func insetLeavesAnEqualEdge() {
        #expect(Rect(x: 0, y: 30, width: 100, height: 50).inset(by: 4) == Rect(x: 4, y: 34, width: 92, height: 42))
        #expect(Rect(x: 0, y: 0, width: 100, height: 6).inset(by: 4) == Rect(x: 4, y: 3, width: 92, height: 0))
    }
}

extension Rect {
    fileprivate func overlaps(_ other: Rect) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }
}

/// Gives the same numbers for the same seed, so that a failure can be repeated (SplitMix64).
private struct SmallGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
