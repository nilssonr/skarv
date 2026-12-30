import Foundation

/// Everything that is wrong now, for the message on screen, `skarv status` and the log.
@MainActor
final class Problems {
    /// Called when `visible` changes.
    var onChange: () -> Void = {}
    /// These stay until they are solved.
    private var lasting: [String] = []
    /// What went wrong with the last action. It goes away after a while, because nobody solves it.
    private var lastAction: String?
    private var timer: Timer?
    private var actionsStarted = 0
    /// The user clicked these away. They come back only if they were solved in between.
    private var dismissed: Set<String> = []
    private let duration: Double

    init(duration: Double = 8) {
        self.duration = duration
    }

    var all: [String] { lasting + (lastAction.map { lasting.contains($0) ? [] : [$0] } ?? []) }

    var visible: [String] { all.filter { !dismissed.contains($0) } }

    func update(_ new: [String]) {
        guard new != lasting else { return }
        change {
            lasting = new
            dismissed.formIntersection(new)
        }
    }

    /// Gives what to call with the result. An app can take long to open, and its success must not hide the problem of an
    /// action that came after it.
    func startAction() -> (String?) -> Void {
        actionsStarted += 1
        let number = actionsStarted
        return { [self] problem in
            if problem != nil || number == actionsStarted { finished(actionWith: problem) }
        }
    }

    /// Nil means that the action worked.
    func finished(actionWith problem: String?) {
        timer?.invalidate()
        timer = nil
        change {
            lastAction = problem
            if let problem { dismissed.remove(problem) }
        }
        guard problem != nil else { return }
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished(actionWith: nil) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func dismiss(_ problem: String) {
        if problem == lastAction { finished(actionWith: nil) }
        guard lasting.contains(problem) else { return }
        change { dismissed.insert(problem) }
    }

    /// After the user tried to solve a problem and it is still there.
    func showAgain(_ problem: String) {
        change { dismissed.remove(problem) }
    }

    private func change(_ work: () -> Void) {
        let (before, shown) = (all, visible)
        work()
        for problem in all where !before.contains(problem) { SkarvApp.log.error("\(problem, privacy: .public)") }
        if visible != shown { onChange() }
    }
}
