import Foundation
import SkarvCore
import Testing

@testable import SkarvMac

struct TmuxTests {
    @Test func findsTheWindowOfAClientUnlessItsPaneMustStay() {
        let clients = "70 @1 0\n701 @2 0\n702 @3 1\n"
        #expect(Tmux.window(of: 701, in: clients) == "@2")
        #expect(Tmux.window(of: 702, in: clients) == nil)
        #expect(Tmux.window(of: 1, in: clients) == nil)
    }

    @Test func entersAtTheNearestPane() {
        #expect(Direction.allCases.map(Tmux.edge) == ["right", "top", "bottom", "left"])
    }

    @Test func findsAProcessBelowAnother() throws {
        #expect(Tmux.clients(below: getpid(), named: "sleep").isEmpty)
        // The shell stays in between, as in a terminal.
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "/bin/sleep 5; true"]
        try shell.run()
        defer { shell.terminate() }
        var found: pid_t?
        for _ in 0..<100 where found == nil {
            found = Tmux.clients(below: getpid(), named: "sleep").first
            usleep(20_000)
        }
        let sleep = try #require(found)
        #expect(sleep != shell.processIdentifier)
        kill(sleep, SIGTERM)
    }
}
