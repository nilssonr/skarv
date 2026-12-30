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
        #expect(tree.frames(in: area, gap: 4, minimums: limits.minimums)[3]!.width == 250)
    }

    @Test func balancingGivesEqualPlaces() {
        var tree = row(0.8)
        tree.balance()
        #expect(frames(tree).mapValues(\.width) == [1: 400, 2: 398, 3: 398])
        var again = tree
        again.balance()
        #expect(again == tree)
    }

    /// The window was wider than its ratio because of a minimum that is forgotten now.
    @Test func anEdgeMovesFromWhereItIsOnScreen() {
        var tree = row()
        let current = SizeLimits(gap: 4, minimums: [1: Size(width: 800, height: 0)])
        tree.resize(1, .east, by: 50, in: area, limits: limits, current: current)
        #expect(frames(tree)[1]!.width == 850)
    }

    // MARK: Minimums

    private func widths(_ tree: LayoutTree, _ minimums: [WindowID: Double]) -> [WindowID: Double] {
        tree.frames(in: area, gap: 4, minimums: minimums.mapValues { Size(width: $0, height: 0) }).mapValues(\.width)
    }

    @Test func aSplitMovesForAWindowThatNeedsMore() {
        #expect(widths(row(), [:]) == [1: 600, 2: 298, 3: 298])
        #expect(widths(row(), [1: 700]) == [1: 700, 2: 248, 3: 248])
        // Windows deeper in the tree make room too.
        #expect(widths(row(), [2: 400, 3: 400]) == [1: 396, 2: 400, 3: 400])
        #expect(widths(row(), [2: 450.5]) == [1: 600, 2: 451, 3: 145])
    }

    @Test func windowsThatNeedMoreThanThereIsShareIt() {
        let widths = widths(row(), [1: 900, 2: 700, 3: 300])
        #expect(widths.values.reduce(0, +) + 8 == area.width)
        #expect(widths[1]! > widths[2]! && widths[2]! > widths[3]!)
    }

    @Test func aNewWindowIsSplitOffInTheDirectionWhereItFits() {
        let area = Rect(x: 0, y: 0, width: 1100, height: 1000)
        var tree = LayoutTree()
        tree.insert(1, beside: nil, in: area, gap: 4)
        tree.insert(2, beside: 1, in: area, gap: 4, minimums: [1: Size(width: 600, height: 350), 2: Size(width: 600, height: 350)])
        #expect(tree.frames(in: area, gap: 4)[2] == Rect(x: 0, y: 502, width: 1100, height: 498))
    }

    @Test func windowsThatArriveTogetherAreSplitInTheDirectionWhereTheyFit() {
        let area = Rect(x: 0, y: 0, width: 1100, height: 1000)
        let minimums = [1: Size(width: 600, height: 350), 2: Size(width: 600, height: 350)] as [WindowID: Size]
        let tree = LayoutTree([1, 2], in: area, gap: 4, minimums: minimums)
        #expect(tree.frames(in: area, gap: 4, minimums: minimums)[2] == Rect(x: 0, y: 502, width: 1100, height: 498))
    }

    @Test func aLargerFrameStaysInTheArea() {
        let place = Rect(x: 1000, y: 400, width: 204, height: 204)
        #expect(place.enlarged(to: Size(width: 100, height: 300), in: area) == Rect(x: 1000, y: 304, width: 204, height: 300))
        #expect(place.enlarged(to: Size(width: 5000, height: 0), in: area) == Rect(x: 0, y: 400, width: 1204, height: 204))
        let left = Rect(x: 0, y: 0, width: 200, height: 604)
        #expect(left.enlarged(to: Size(width: 500, height: 0), in: area) == Rect(x: 0, y: 0, width: 500, height: 604))
    }

    /// Whatever happens, the places fill the area, and no window gets less than it needs.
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
            let window = WindowID(random(7) + 1)
            if random(20) == 0 {
                tree.balance()
            } else {
                tree.resize(window, Direction.allCases[random(4)], by: Double(random(300) + 1), in: area, limits: limits)
            }
            let after = tree.frames(in: area, gap: 4, minimums: limits.minimums)
            for (id, frame) in after {
                #expect(frame.width >= limits.minimum(of: id, .sideBySide))
                #expect(frame.height >= limits.minimum(of: id, .topAndBottom))
                #expect(frame.x >= 0 && frame.y >= 0 && frame.x + frame.width <= 3000 && frame.y + frame.height <= 1684)
            }
            #expect(after.count == 7)
        }
    }
}
