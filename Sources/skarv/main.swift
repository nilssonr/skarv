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
    case ["service", "install"]:
        print(try LoginService.install())
    case ["service", "uninstall"]:
        print(try LoginService.uninstall())
    case ["config", "check"]:
        // Works without the app, for example before it is started for the first time.
        _ = try ConfigFile.standard.read()
        print("The config file is correct")
    case ["--version"]:
        print(skarvVersion)
    default:
        _ = try Command(words: words)
        let reply = try CommandSocket.send(words)
        guard reply.succeeded else { fail(reply.text) }
        if !reply.text.isEmpty { print(reply.text) }
    }
} catch let error as Command.Unknown {
    fail(error.description)
} catch let error as ConfigFile.Failure {
    fail(error.description)
} catch InstanceLock.Failure.alreadyRunning where LoginService.isThisProcess {
    // Otherwise macOS would try again every ten seconds.
    exit(0)
} catch {
    fail(error.localizedDescription)
}
