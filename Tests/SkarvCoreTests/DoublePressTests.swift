import Testing

@testable import SkarvCore

struct DoublePressTests {
    /// Each step is a time, the keys that are down, and how many keys and clicks there were so far.
    private func opens(_ steps: [(Double, Set<SheetKey>, UInt64)]) -> [Bool] {
        var press = DoublePress()
        return steps.map { press.changed(.lshift, held: $0.1, at: $0.0, inputs: $0.2) }
    }

    @Test func countsWhenTheSecondPressEnds() {
        #expect(opens([(0, [.lshift], 5), (0.1, [], 5), (0.2, [.lshift], 5), (0.3, [], 5)]) == [false, false, false, true])
    }

    @Test func aThirdPressStartsOver() {
        let steps = (0..<8).map { (Double($0) / 10, $0 % 2 == 0 ? [.lshift] : [], 0) as (Double, Set<SheetKey>, UInt64) }
        #expect(opens(steps) == [false, false, false, true, false, false, false, true])
    }

    @Test(arguments: [1, 2, 3]) func anotherKeyOrClickCancels(before step: Int) {
        let steps: [(Double, Set<SheetKey>)] = [(0, [.lshift]), (0.1, []), (0.2, [.lshift]), (0.3, [])]
        #expect(!opens(steps.enumerated().map { ($1.0, $1.1, $0 < step ? 5 : 6) }).contains(true))
    }

    @Test func slowPressesDontCount() {
        #expect(!opens([(0, [.lshift], 0), (0.1, [], 0), (0.4, [.lshift], 0), (0.5, [], 0)]).contains(true))
        #expect(!opens([(0, [.lshift], 0), (0.1, [], 0), (0.2, [.lshift], 0), (0.9, [], 0)]).contains(true))
    }

    @Test func otherModifiersCancel() {
        #expect(!opens([(0, [.rshift], 0), (0.1, [], 0), (0.2, [.rshift], 0), (0.3, [], 0)]).contains(true))
        #expect(!opens([(0, [.lshift], 0), (0.1, [], 0), (0.15, [.rshift], 0), (0.2, [], 0), (0.25, [.lshift], 0), (0.3, [], 0)]).contains(true))
        #expect(!opens([(0, [.lcmd], 0), (0.1, [.lcmd, .lshift], 0), (0.15, [.lcmd], 0), (0.2, [.lcmd, .lshift], 0), (0.25, [.lshift], 0), (0.3, [], 0)]).contains(true))
        var press = DoublePress()
        let withFn = [([.lshift], 0.0), ([], 0.1), ([.lshift], 0.2), ([], 0.3)] as [(Set<SheetKey>, Double)]
        #expect(!withFn.map { press.changed(.lshift, held: $0.0, others: true, at: $0.1, inputs: 0) }.contains(true))
    }
}
