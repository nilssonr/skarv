import Testing

@testable import SkarvCore

struct CommandTests {
    @Test func everyCommandCanBeTyped() throws {
        for command in Command.allCases {
            #expect(try Command(words: command.rawValue.split(separator: " ").map(String.init)) == command)
        }
    }

    @Test func anUnknownCommandNamesTheValidOnes() {
        let error = #expect(throws: Command.Unknown.self) { try Command(words: ["fly", "away"]) }
        #expect(error?.description == "unknown command \"fly away\". Valid commands: status, config check")
    }
}
