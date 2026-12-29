import Foundation
import SkarvCore
import SkarvMac

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("skarv: \(message)\n".utf8))
    exit(1)
}

let words = Array(CommandLine.arguments.dropFirst())
do {
    switch words {
    case []:
        try SkarvApp.run()
    case ["--version"]:
        print(skarvVersion)
    default:
        _ = try Command(words: words)
        let reply = try CommandSocket.send(words)
        guard reply.succeeded else { fail(reply.text) }
        print(reply.text)
    }
} catch let error as Command.Unknown {
    fail(error.description)
} catch {
    fail(error.localizedDescription)
}
