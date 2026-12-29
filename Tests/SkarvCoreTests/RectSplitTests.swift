import Testing

@testable import SkarvCore

struct RectSplitTests {
    let screen = Rect(x: 4, y: 40, width: 1792, height: 1125)

    @Test func sideBySide() {
        let (left, right) = screen.split(.sideBySide, gap: 4)
        #expect(left == Rect(x: 4, y: 40, width: 894, height: 1125))
        #expect(right == Rect(x: 902, y: 40, width: 894, height: 1125))
    }

    @Test func topAndBottomWithAnOddHeight() {
        let (top, bottom) = screen.split(.topAndBottom, gap: 4)
        #expect(top == Rect(x: 4, y: 40, width: 1792, height: 561))
        #expect(bottom == Rect(x: 4, y: 605, width: 1792, height: 560))
    }

    @Test func ratioIsTheShareOfTheFirstPart() {
        let (left, right) = screen.split(.sideBySide, ratio: 0.25, gap: 4)
        #expect(left.width == 447)
        #expect(right == Rect(x: 455, y: 40, width: 1341, height: 1125))
    }

    @Test(arguments: [0, 0.1, 1.0 / 3, 0.5, 0.9, 1])
    func partsAndGapFillTheArea(ratio: Double) {
        for width in [0, 1, 3.5, 101, 1792] {
            let area = Rect(x: 10, y: 0, width: width, height: 50)
            let (first, second) = area.split(.sideBySide, ratio: ratio, gap: 4)
            #expect(first.x == area.x)
            #expect(first.width >= 0 && second.width >= 0)
            #expect(second.x >= first.x + first.width)
            #expect(second.x + second.width == area.x + area.width)
        }
    }

    @Test func gapLargerThanTheArea() {
        let (first, second) = Rect(x: 0, y: 0, width: 3, height: 50).split(.sideBySide, gap: 4)
        #expect(first.width == 0)
        #expect(second == Rect(x: 3, y: 0, width: 0, height: 50))
    }
}
