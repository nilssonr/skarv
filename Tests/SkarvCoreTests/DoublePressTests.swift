import Testing

@testable import SkarvCore

struct DoublePressTests {
    private typealias Step = (time: Double, held: Set<SheetKey>)
    private let twice: [Step] = [(0, [.lshift]), (0.1, []), (0.2, [.lshift]), (0.3, [])]

    /// Another key is pressed, or there is a click, just before step number `input`.
    private func opens(_ steps: [Step], input: Int? = nil, fn: Bool = false) -> [Bool] {
        var press = DoublePress()
        return steps.enumerated().map { index, step in
            if index == input { press.cancel() }
            return press.changed(.lshift, held: step.held, others: fn, at: step.time)
        }
    }

    @Test func countsWhenTheSecondPressEnds() {
        #expect(opens(twice) == [false, false, false, true])
    }

    @Test func aThirdPressStartsOver() {
        #expect(opens(twice + twice.map { ($0.time + 0.4, $0.held) }) == [false, false, false, true, false, false, false, true])
    }

    @Test(arguments: [1, 2, 3]) func anotherKeyOrClickCancels(before step: Int) {
        #expect(!opens(twice, input: step).contains(true))
    }

    @Test func waitsOnlyBetweenThePresses() {
        var press = DoublePress()
        let waits = twice.map { step in
            _ = press.changed(.lshift, held: step.held, at: step.time)
            return press.isWaiting
        }
        #expect(waits == [true, true, true, false])
    }

    @Test func slowPressesDontCount() {
        #expect(!opens([(0, [.lshift]), (0.1, []), (0.4, [.lshift]), (0.5, [])]).contains(true))
        #expect(!opens([(0, [.lshift]), (0.1, []), (0.2, [.lshift]), (0.9, [])]).contains(true))
    }

    @Test func otherModifiersCancel() {
        #expect(!opens(twice.map { ($0.time, $0.held.isEmpty ? [] : [.rshift]) }).contains(true))
        #expect(!opens([(0, [.lshift]), (0.1, []), (0.15, [.rshift]), (0.2, []), (0.25, [.lshift]), (0.3, [])]).contains(true))
        #expect(
            !opens([(0, [.lcmd]), (0.1, [.lcmd, .lshift]), (0.15, [.lcmd]), (0.2, [.lcmd, .lshift]), (0.25, [.lshift]), (0.3, [])])
                .contains(true))
        #expect(!opens(twice, fn: true).contains(true))
    }
}
