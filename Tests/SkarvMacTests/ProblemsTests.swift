import Foundation
import Testing

@testable import SkarvMac

@MainActor
struct ProblemsTests {
    @Test func aProblemStaysUntilItIsSolved() {
        let problems = Problems()
        var changes = 0
        problems.onChange = { changes += 1 }
        problems.update(["config"])
        problems.update(["config"])
        #expect(problems.visible == ["config"])
        problems.update([])
        #expect(problems.visible.isEmpty)
        #expect(changes == 2)
    }

    @Test func aProblemThatWasClosedOnlyComesBackAfterItWasSolved() {
        let problems = Problems()
        problems.update(["config", "shortcut"])
        problems.dismiss("config")
        problems.update(["config"])
        #expect(problems.visible.isEmpty)
        #expect(problems.all == ["config"])
        problems.update([])
        problems.update(["config"])
        #expect(problems.visible == ["config"])
    }

    @Test func theProblemOfAnActionGoesAwayWithTheNextOneThatWorksOrAClick() {
        let problems = Problems()
        problems.finished(actionWith: "no desktop 9")
        problems.finished(actionWith: "no desktop 9")
        #expect(problems.visible == ["no desktop 9"])
        problems.finished(actionWith: nil)
        #expect(problems.all.isEmpty)
        problems.finished(actionWith: "no desktop 9")
        problems.dismiss("no desktop 9")
        #expect(problems.all.isEmpty)
        problems.finished(actionWith: "no desktop 9")
        #expect(problems.visible == ["no desktop 9"])
    }

    @Test func anOlderActionThatWorksDoesNotHideANewerProblem() {
        let problems = Problems()
        let open = problems.startAction()
        let move = problems.startAction()
        move("no desktop 9")
        open(nil)
        #expect(problems.visible == ["no desktop 9"])
        problems.startAction()(nil)
        #expect(problems.all.isEmpty)
    }

    @Test func anotherFailedAttemptShowsTheProblemAgain() {
        let problems = Problems()
        problems.update(["config"])
        problems.dismiss("config")
        problems.showAgain("config")
        #expect(problems.visible == ["config"])
    }

    @Test func theProblemOfAnActionGoesAwayByItself() async throws {
        let problems = Problems(duration: 0.05)
        problems.finished(actionWith: "no desktop 9")
        for _ in 0..<100 where !problems.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(problems.all.isEmpty)
    }
}
