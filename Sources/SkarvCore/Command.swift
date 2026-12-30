/// Something the user can ask the running app to do.
public enum Command: Equatable, Sendable {
    case status
    case quit
    /// The same actions as in shortcuts.
    case perform(Action)

    public struct Unknown: Error, Equatable, CustomStringConvertible {
        public let words: [String]

        public var description: String {
            "unknown command \"\(words.joined(separator: " "))\". Valid commands: status, quit, config check, "
                + "service install (or uninstall), "
                + "balance, focus west, navigate west, warp west, resize west 50 (or south, north, east), "
                + "toggle float (or zoom, fullscreen) and move to desktop 2"
        }
    }

    public init(words: [String]) throws(Unknown) {
        let text = words.joined(separator: " ")
        if text == "status" {
            self = .status
        } else if text == "quit" {
            self = .quit
        } else if let action = Action(words: text) {
            self = .perform(action)
        } else {
            throw Unknown(words: words)
        }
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
