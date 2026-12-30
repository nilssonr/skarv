import Foundation
import SkarvCore
import Testing

@testable import SkarvMac

@MainActor
struct ConfigWatcherTests {
    private let folder = URL.temporaryDirectory.appending(path: "skarv-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "skarv.toml") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func write(_ gap: String, to url: URL? = nil, replacing: Bool = false) throws {
        try Data("[layout]\ngap = \(gap)\n".utf8).write(to: url ?? file, options: replacing ? .atomic : [])
    }

    /// The first check notices the change, and the second sees that the file is complete.
    private func checkTwice(_ watcher: ConfigWatcher) {
        watcher.check()
        watcher.check()
    }

    @Test(arguments: [false, true]) func aSavedChangeIsRead(replacing: Bool) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("10")
        let watcher = ConfigWatcher(ConfigFile(url: file))
        var changes: [Double] = []
        watcher.onChange = { changes.append($0.config.gap) }
        #expect(watcher.loaded.config.gap == 10)
        checkTwice(watcher)
        #expect(changes.isEmpty)
        try write("111", replacing: replacing)
        watcher.check()
        #expect(changes.isEmpty)
        checkTwice(watcher)
        #expect(changes == [111])
    }

    @Test func aMistakeKeepsTheSettingsFromBefore() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("10")
        let watcher = ConfigWatcher(ConfigFile(url: file))
        try write("wide")
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 10)
        #expect(watcher.loaded.failure?.description.contains("line 2") == true)
        try FileManager.default.removeItem(at: file)
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 10)
        try write("7")
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 7)
        #expect(watcher.loaded.failure == nil)
    }

    @Test func aFileThatBecomesReadableIsRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("10")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let watcher = ConfigWatcher(ConfigFile(url: file))
        #expect(watcher.loaded.failure != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 10)
    }

    @Test func aChangeBehindASymbolicLinkIsRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (first, second) = (folder.appending(path: "first.toml"), folder.appending(path: "second.toml"))
        try write("10", to: first)
        try write("20", to: second)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: first)
        let watcher = ConfigWatcher(ConfigFile(url: file))
        try write("111", to: first, replacing: true)
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 111)
        // The link itself can also point to another file.
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: second)
        checkTwice(watcher)
        #expect(watcher.loaded.config.gap == 20)
    }
}
