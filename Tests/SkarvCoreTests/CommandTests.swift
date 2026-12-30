import Testing

@testable import SkarvCore

struct CommandTests {
    @Test func readsCommandsAndActions() throws {
        #expect(try Command(words: ["status"]) == .status)
        #expect(try Command(words: ["focus", "west"]) == .perform(.focus(.west)))
        #expect(try Command(words: ["warp", "south"]) == .perform(.warp(.south)))
    }

    @Test func anUnknownCommandNamesTheValidOnes() {
        for words in [["fly", "away"], ["focus"], ["focus", "left"], []] {
            let error = #expect(throws: Command.Unknown.self) { try Command(words: words) }
            #expect(error?.description.hasPrefix("unknown command \"\(words.joined(separator: " "))\". Valid commands: status") == true)
        }
    }
}
