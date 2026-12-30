import Testing

@testable import SkarvCore

struct CommandTests {
    @Test func readsCommandsAndActions() throws {
        #expect(try Command(words: ["status"]) == .status)
        #expect(try Command(words: ["quit"]) == .quit)
        #expect(try Command(words: ["focus", "west"]) == .perform(.focus(.west)))
        #expect(try Command(words: ["navigate", "east"]) == .perform(.navigate(.east)))
        #expect(try Command(words: ["warp", "south"]) == .perform(.warp(.south)))
        #expect(try Command(words: ["resize", "east", "50"]) == .perform(.resize(.east, by: 50)))
        #expect(try Command(words: ["balance"]) == .perform(.balance))
        #expect(try Command(words: ["toggle", "zoom"]) == .perform(.toggle(.zoom)))
        #expect(try Command(words: ["move", "to", "desktop", "2"]) == .perform(.move(desktop: 2)))
    }

    @Test func anUnknownCommandNamesTheValidOnes() {
        for words in [["fly", "away"], ["focus"], ["focus", "left"], ["resize", "west"], ["resize", "west", "-5"], ["balance", "west"], ["toggle"], ["move", "to", "desktop", "0"], []] {
            let error = #expect(throws: Command.Unknown.self) { try Command(words: words) }
            #expect(error?.description.hasPrefix("unknown command \"\(words.joined(separator: " "))\". Valid commands: status") == true)
        }
    }
}
