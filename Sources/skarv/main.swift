import Foundation
import SkarvCore
import SkarvMac

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("skarv: \(message)\n".utf8))
    exit(1)
}

switch Array(CommandLine.arguments.dropFirst()) {
case []:
    do {
        try SkarvApp.run()
    } catch {
        fail(error.localizedDescription)
    }
case ["--version"]:
    print(skarvVersion)
case let arguments:
    fail("unknown command \"\(arguments.joined(separator: " "))\". Valid: --version")
}
