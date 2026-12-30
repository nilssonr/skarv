import Darwin
import Foundation
import SkarvCore

/// tmux in a terminal window. skarv finds it by the processes below the terminal, so windows that share one process, such as
/// tabs, can't be told apart.
enum Tmux {
    private struct Entry {
        var id: pid_t
        var parent: pid_t
        var name: String
    }

    /// The tmux client that runs below an app.
    static func client(below app: AppID, named name: String = "tmux") -> pid_t? {
        let children = Dictionary(grouping: processes(), by: \.parent)
        var found = [app]
        var index = 0
        while index < found.count {
            for child in children[found[index]] ?? [] where child.id != found[index] {
                if child.name == name { return child.id }
                found.append(child.id)
            }
            index += 1
        }
        return nil
    }

    /// Processes of all users, because `login` between a terminal and its shell belongs to root.
    private static func processes() -> [Entry] {
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&name, 4, nil, &size, nil, 0) == 0 else { return [] }
        // Some more, in case processes start in between.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 64)
        size = list.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&name, 4, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).map { process in
            let name = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return Entry(id: process.kp_proc.p_pid, parent: process.kp_eproc.e_ppid, name: name)
        }
    }

    /// Selects the pane on the side where the user comes in. Otherwise tmux stays at the last one, and panes would be skipped.
    static func enter(_ app: AppID, going direction: Direction) {
        guard let client = client(below: app) else { return }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = Int(proc_pidpath(client, &buffer, UInt32(buffer.count)))
        guard length > 0 else { return }
        let tmux = URL(filePath: String(decoding: buffer.prefix(length).map(UInt8.init(bitPattern:)), as: UTF8.self))
        Task.detached {
            do {
                let clients = try run(tmux, ["list-clients", "-F", "#{client_pid} #{window_id} #{window_zoomed_flag}"])
                guard let window = window(of: client, in: clients) else { return }
                _ = try run(tmux, ["select-pane", "-t", "\(window).\(pane(for: direction))"])
            } catch {
                SkarvApp.log.error("tmux didn't select a pane: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Nil if a pane is zoomed, because selecting another one would end that.
    static func window(of client: pid_t, in clients: String) -> String? {
        for line in clients.split(separator: "\n") {
            let words = line.split(separator: " ")
            if words.count == 3, words[0] == "\(client)" { return words[2] == "0" ? String(words[1]) : nil }
        }
        return nil
    }

    static func pane(for direction: Direction) -> String {
        switch direction {
        case .west: "{right}"
        case .south: "{top}"
        case .north: "{bottom}"
        case .east: "{left}"
        }
    }

    private struct Failure: LocalizedError {
        var errorDescription: String?
    }

    private static func run(_ program: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        let (output, errors) = (Pipe(), Pipe())
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let problem = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(errorDescription: problem) }
        return text
    }
}
