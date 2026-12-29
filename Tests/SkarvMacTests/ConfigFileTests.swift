import Foundation
import SkarvCore
import Testing

@testable import SkarvMac

struct ConfigFileTests {
    private let file = ConfigFile(url: .temporaryDirectory.appending(path: "skarv-\(UUID().uuidString).toml"))

    @Test func aMissingFileSaysWhereToPutOne() {
        let error = #expect(throws: ConfigFile.Failure.self) { try file.read() }
        #expect(error?.description.contains(file.url.lastPathComponent) == true)
        #expect(error?.description.contains(ConfigFile.example) == true)
    }

    @Test func aMistakeNamesTheFileAndTheLine() throws {
        defer { try? FileManager.default.removeItem(at: file.url) }
        try Data("[layout]\ngap = x".utf8).write(to: file.url)
        let error = #expect(throws: ConfigFile.Failure.self) { try file.read() }
        #expect(error?.description.hasSuffix(".toml, line 2: \"x\" needs quotes, unless it is a number, true or false") == true)
        try Data([0x61, 0xFF]).write(to: file.url)
        #expect(throws: ConfigFile.Failure.self) { try file.read() }
    }

    /// The example must stay correct, and say the truth about the defaults.
    @Test func theExampleHasTheDefaultSettings() throws {
        let example = URL(filePath: #filePath).appending(path: "../../../skarv.example.toml").standardized
        #expect(try ConfigFile(url: example).read() == Config())
    }
}
