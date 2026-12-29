import Foundation
import Testing

@testable import SkarvMac

struct InstanceLockTests {
    let url = URL.temporaryDirectory.appending(path: "skarv-tests-\(UUID().uuidString)/lock")

    @Test func aSecondCopyIsRefusedUntilTheFirstEnds() throws {
        var first: InstanceLock? = try InstanceLock(at: url)
        #expect(throws: InstanceLock.Failure.alreadyRunning) { try InstanceLock(at: url) }
        withExtendedLifetime(first) {}
        first = nil
        #expect(throws: Never.self) { try InstanceLock(at: url) }
        try FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
