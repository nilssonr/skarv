import Testing

@testable import SkarvCore

struct ResizingTests {
    let area = Rect(x: 0, y: 0, width: 1204, height: 604)
    let limits = SizeLimits(gap: 4)

    /// 1 on the left, 2 above 3 on the right.
    private func threeWindows() -> LayoutTree {
        var tree = LayoutTree()
        tree.insert(1, beside: nil, in: area, gap: 4)
        tree.insert(2, beside: 1, in: area, gap: 4)
        tree.root = tree.root!.replacing(2) { .split(.topAndBottom, ratio: 0.5, first: .window(2), second: .window(3)) }
        return tree
    }

    private func row(_ ratio: Double = 0.5) -> LayoutTree {
        var tree = LayoutTree()
        tree.root = .split(
            .sideBySide, ratio: 0.5, first: .window(1),
            second: .split(.sideBySide, ratio: ratio, first: .window(2), second: .window(3)))
        return tree
    }

    private func frames(_ tree: LayoutTree) -> [WindowID: Rect] { tree.frames(in: area, gap: 4) }

    @Test func theSharedEdgeMovesInTheDirection() {
        for (window, direction, width) in [(1, .east, 650), (1, .west, 550), (2, .west, 550), (3, .east, 650)]
            as [(WindowID, Direction, Double)]
        {
            var tree = threeWindows()
            tree.resize(window, direction, by: 50, in: area, limits: limits)
            #expect(frames(tree)[1]!.width == width)
            #expect(frames(tree)[2]!.width == 1200 - width)
        }
        var tree = threeWindows()
        tree.resize(3, .north, by: 50, in: area, limits: limits)
        #expect(frames(tree)[2]!.height == 250)
        #expect(frames(tree)[1]!.width == 600)
    }

    @Test func theClosestSplitMoves() {
        var tree = row()
        tree.resize(2, .west, by: 50, in: area, limits: limits)
        #expect(frames(tree)[1]!.width == 600)
        #expect(frames(tree)[2]!.width == 248)
        #expect(frames(tree)[3]!.width == 348)
    }

    @Test func nothingHappensWithoutASplitInThatDirection() {
        var tree = threeWindows()
        tree.resize(1, .south, by: 50, in: area, limits: limits)
        tree.resize(99, .east, by: 50, in: area, limits: limits)
        #expect(tree == threeWindows())
    }

    @Test func theEdgeStopsAtTheSmallestSize() {
        var tree = row()
        for _ in 1...30 { tree.resize(1, .east, by: 50, in: area, limits: limits) }
        // Both windows on the other side keep the smallest width.
        #expect(frames(tree).mapValues(\.width) == [1: 996, 2: 100, 3: 100])
        for _ in 1...30 { tree.resize(1, .west, by: 50, in: area, limits: limits) }
        #expect(frames(tree)[1]!.width == 100)
    }

    @Test func anAppsOwnMinimumStopsTheEdgeToo() {
        var tree = row()
        let limits = SizeLimits(gap: 4, minimums: [3: Size(width: 250, height: 0)])
        for _ in 1...10 { tree.resize(1, .east, by: 50, in: area, limits: limits) }
        #expect(frames(tree)[3]!.width == 250)
    }

    @Test func aWindowThatIsTooSmallCanOnlyGrow() {
        var tree = threeWindows()
        let limits = SizeLimits(gap: 4, minimums: [1: Size(width: 700, height: 0)])
        tree.resize(1, .west, by: 50, in: area, limits: limits)
        #expect(frames(tree)[1]!.width == 600)
        tree.resize(1, .east, by: 50, in: area, limits: limits)
        #expect(frames(tree)[1]!.width == 650)
    }

    @Test func aWindowGrowsOnTheSideOfItsSplit() {
        var tree = threeWindows()
        tree.grow(3, to: Size(width: 700.5, height: 400), in: area, limits: limits)
        #expect(frames(tree)[3] == Rect(x: 503, y: 204, width: 701, height: 400))
        // The others stop it from taking everything.
        tree.grow(3, to: Size(width: 5000, height: 5000), in: area, limits: limits)
        #expect(frames(tree)[1]!.width == 100)
        #expect(frames(tree)[2]!.height == 100)
    }

    @Test func aWindowGrowsPastItsSplitIfTheOtherSideIsTooSmall() {
        var tree = row()
        tree.resize(1, .east, by: 100, in: area, limits: limits)
        let minimums = [2: Size(width: 290, height: 0), 3: Size(width: 290, height: 0)] as [WindowID: Size]
        tree.grow(2, to: Size(width: 290, height: 604), in: area, limits: SizeLimits(gap: 4, minimums: [2: minimums[2]!]))
        #expect(frames(tree).mapValues(\.width) == [1: 700, 2: 290, 3: 206])
        tree.grow(3, to: Size(width: 290, height: 604), in: area, limits: SizeLimits(gap: 4, minimums: minimums))
        #expect(frames(tree).mapValues(\.width) == [1: 616, 2: 290, 3: 290])
    }

    @Test func balancingGivesEqualPlaces() {
        var tree = row(0.8)
        tree.balance(in: area, limits: limits)
        let widths = frames(tree).mapValues(\.width)
        #expect(widths == [1: 400, 2: 398, 3: 398])
        var again = tree
        again.balance(in: area, limits: limits)
        #expect(again == tree)
    }

    @Test func balancingLeavesRoomForMinimums() {
        var tree = row(0.8)
        tree.balance(in: area, limits: SizeLimits(gap: 4, minimums: [3: Size(width: 700, height: 0)]))
        #expect(frames(tree)[3]!.width >= 700)
        #expect(frames(tree)[2]!.width >= 100)
    }

    /// Whatever happens, the places fill the area, and no window that was large enough gets too small.
    @Test(arguments: 1...30 as ClosedRange<UInt64>)
    func randomChangesKeepTheLimits(seed: UInt64) {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func random(_ count: Int) -> Int {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Int(state % UInt64(count))
        }
        let area = Rect(x: 0, y: 0, width: 3000, height: 1684)
        var tree = LayoutTree((1...7).map { WindowID($0) }, in: area, gap: 4)
        let limits = SizeLimits(gap: 4, minimums: [2: Size(width: 420, height: 260), 5: Size(width: 300, height: 333)])
        for _ in 1...200 {
            let before = tree.frames(in: area, gap: 4)
            let window = WindowID(random(7) + 1)
            if random(20) == 0 {
                tree.balance(in: area, limits: limits)
            } else {
                tree.resize(window, Direction.allCases[random(4)], by: Double(random(300) + 1), in: area, limits: limits)
            }
            let after = tree.frames(in: area, gap: 4)
            for (id, frame) in after {
                #expect(frame.width >= min(limits.minimum(of: id, .sideBySide), before[id]!.width))
                #expect(frame.height >= min(limits.minimum(of: id, .topAndBottom), before[id]!.height))
                #expect(frame.x >= 0 && frame.y >= 0 && frame.x + frame.width <= 3000 && frame.y + frame.height <= 1684)
            }
            #expect(tree.windows == [1, 2, 3, 4, 5, 6, 7])
        }
    }
}
