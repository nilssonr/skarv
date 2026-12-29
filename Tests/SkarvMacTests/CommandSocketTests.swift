import Foundation
import SkarvCore
import Testing

@testable import SkarvMac

@Suite(.timeLimit(.minutes(1)))
struct CommandSocketTests {
    // Kept short, because a socket path can only have 103 characters.
    let url = URL(filePath: "/tmp/skarv-\(UUID().uuidString.prefix(8))")

    private func send(_ words: [String]) async throws -> Reply {
        try await Task.detached { [url] in try CommandSocket.send(words, to: url) }.value
    }

    @Test func answersAndPassesOnFailures() async throws {
        defer { unlink(url.path) }
        try CommandSocket.listen(at: url) { Reply(succeeded: $0 != ["bad"], text: $0.joined(separator: "|")) }
        #expect(try await send(["å b", "c"]) == Reply(succeeded: true, text: "å b|c"))
        #expect(try await send(["bad"]) == Reply(succeeded: false, text: "bad"))
        let long = String(repeating: "x", count: 100_000)
        #expect(try await send([long]).text == long)
    }

    @Test func onlyTheUserCanOpenIt() throws {
        defer { unlink(url.path) }
        try CommandSocket.listen(at: url) { _ in Reply(succeeded: true, text: "") }
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func aSilentClientDoesNotBlockTheNextOne() async throws {
        defer { unlink(url.path) }
        try CommandSocket.listen(at: url) { _ in Reply(succeeded: true, text: "ok") }
        let silent = Process()
        silent.executableURL = URL(filePath: "/usr/bin/nc")
        silent.arguments = ["-U", url.path]
        silent.standardInput = Pipe()
        try silent.run()
        defer { silent.terminate() }
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await send(["status"]).text == "ok")
    }

    @Test func aClientThatGivesUpDoesNotEndTheApp() async throws {
        defer { unlink(url.path) }
        try CommandSocket.listen(at: url) { _ in
            usleep(300_000)
            return Reply(succeeded: true, text: String(repeating: "x", count: 500_000))
        }
        let impatient = Process()
        impatient.executableURL = URL(filePath: "/usr/bin/perl")
        impatient.arguments = [
            "-MSocket", "-e",
            "socket(S, PF_UNIX, SOCK_STREAM, 0); connect(S, sockaddr_un($ARGV[0])) or die; syswrite(S, '[\"a\"]'); shutdown(S, 1)",
            url.path,
        ]
        try impatient.run()
        impatient.waitUntilExit()
        #expect(impatient.terminationStatus == 0)
        #expect(try await send(["status"]).succeeded)
    }

    @Test func saysWhenTheAppIsNotRunning() async throws {
        await #expect(throws: CommandSocket.Failure.notRunning) { try await send(["status"]) }
    }
}
