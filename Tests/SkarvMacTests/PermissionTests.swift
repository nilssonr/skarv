import Testing

@testable import SkarvMac

@MainActor
struct PermissionTests {
    @Test func reportsTheStartAndEveryChangeOnce() {
        var now = Permission.none
        var reported: [Permission] = []
        let watcher = PermissionWatcher(read: { now }) { reported.append($0) }
        watcher.start()
        watcher.check()
        now = .chosenAppsOnly
        watcher.check()
        watcher.check()
        now = .full
        watcher.check()
        now = .none
        watcher.check()
        #expect(reported == [.none, .chosenAppsOnly, .full, .none])
    }

    @Test func onlyFullAccessNeedsNoMessage() {
        #expect(PermissionWindow.text(for: .none) != nil)
        #expect(PermissionWindow.text(for: .chosenAppsOnly) != nil)
        #expect(PermissionWindow.text(for: .full) == nil)
    }
}
