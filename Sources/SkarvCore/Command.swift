/// Something the user can ask the running app to do.
public enum Command: String, CaseIterable, Sendable {
    case status

    public struct Unknown: Error, Equatable, CustomStringConvertible {
        public let words: [String]

        public var description: String {
            let valid = (Command.allCases.map(\.rawValue) + ["config check"]).joined(separator: ", ")
            return "unknown command \"\(words.joined(separator: " "))\". Valid commands: \(valid)"
        }
    }

    public init(words: [String]) throws(Unknown) {
        guard let command = Command(rawValue: words.joined(separator: " ")) else { throw Unknown(words: words) }
        self = command
    }
}

/// What the app answers. The `skarv` command prints the text, and exits with an error if it failed.
public struct Reply: Codable, Equatable, Sendable {
    public let succeeded: Bool
    public let text: String

    public init(succeeded: Bool, text: String) {
        self.succeeded = succeeded
        self.text = text
    }
}
