import Testing

@testable import SkarvCore

struct PendingCheckTests {
    var pending = PendingCheck()

    private mutating func request(_ time: Double) -> Bool { pending.request(at: time) }
    private mutating func fires(_ time: Double) -> Bool { pending.fires(time) }

    @Test mutating func runsOnceAndCanBeAskedForAgain() {
        #expect(request(1))
        #expect(fires(1))
        #expect(!fires(1))
        #expect(request(2))
    }

    @Test mutating func aSoonerCheckReplacesALaterOne() {
        #expect(request(2))
        #expect(!request(3))
        #expect(!request(2))
        #expect(request(1))
        #expect(fires(1))
        #expect(!fires(2))
    }

    /// Every check during Mission Control starts the wait again, and the timer checks too.
    @Test mutating func aLongMissionControlLeavesOneCheckWaiting() {
        var desktop = DesktopSwitch()
        var timers: [Double] = []
        for step in 0..<400 {
            let time = Double(step) * 0.05
            let isDue = timers.contains { $0 <= time && pending.fires($0) }
            timers.removeAll { $0 <= time }
            guard isDue || step.isMultiple(of: 5) else { continue }
            desktop.update(showing: [1], known: [1, 2], windows: [[2]], at: time)
            if let next = desktop.nextCheck(after: time), pending.request(at: next) { timers.append(next) }
            #expect(timers.count == 1)
        }
    }
}
