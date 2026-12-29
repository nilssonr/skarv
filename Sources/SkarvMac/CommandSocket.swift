import Foundation
import SkarvCore
import Synchronization

/// Connects the `skarv` command to the running app. The socket is in a folder that only the user can
/// open. A request is a JSON array of words and the answer is a `Reply`. Each side closes its half of
/// the connection when it has written everything.
public enum CommandSocket {
    public enum Failure: LocalizedError, Equatable {
        case notRunning
        case noAnswer
        case pathTooLong(String)
        case system(String, code: Int32)

        public var errorDescription: String? {
            switch self {
            case .notRunning: "not running. Open skarv.app to start it"
            case .noAnswer: "the running app didn't answer"
            case .pathTooLong(let path): "the socket path is too long for macOS: \(path)"
            case .system(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
            }
        }
    }

    static let largestMessage = 1 << 20

    /// Sends a command to the running app and waits for the answer.
    public static func send(_ words: [String], to url: URL = SkarvApp.folder.appending(path: "socket")) throws -> Reply {
        let connection = try open()
        defer { close(connection) }
        try setTimeout(connection, seconds: 5)
        guard try withAddress(url, { connect(connection, $0, $1) }) == 0 else {
            throw [ENOENT, ECONNREFUSED].contains(errno) ? Failure.notRunning : Failure.system("connect", code: errno)
        }
        try write(JSONEncoder().encode(words), to: connection)
        guard let answer = read(from: connection), let reply = try? JSONDecoder().decode(Reply.self, from: answer) else {
            throw Failure.noAnswer
        }
        return reply
    }

    /// Answers commands until the process ends. The caller must hold the instance lock, because this
    /// replaces a socket that an earlier copy left behind.
    static func listen(at url: URL, answer: @escaping @MainActor @Sendable ([String]) async -> Reply) throws {
        let listener = try open()
        unlink(url.path)
        guard try withAddress(url, { bind(listener, $0, $1) }) == 0 else { throw Failure.system("bind", code: errno) }
        guard chmod(url.path, 0o600) == 0 else { throw Failure.system("chmod", code: errno) }
        guard Darwin.listen(listener, 8) == 0 else { throw Failure.system("listen", code: errno) }

        let thread = Thread {
            while true {
                let connection = accept(listener, nil, nil)
                guard connection >= 0 else {
                    // Too many open files, for example. Wait instead of spinning.
                    if errno != EINTR && errno != ECONNABORTED { usleep(100_000) }
                    continue
                }
                serve(connection, answer: answer)
                close(connection)
            }
        }
        thread.name = "skarv commands"
        thread.start()
    }

    private static func serve(_ connection: Int32, answer: @escaping @MainActor @Sendable ([String]) async -> Reply) {
        // A client that sends nothing must not block the others for long.
        guard (try? setTimeout(connection, seconds: 1)) != nil,
            let request = read(from: connection),
            let words = try? JSONDecoder().decode([String].self, from: request)
        else { return }
        // This is a thread of its own, so it can wait for the main thread.
        let answered = DispatchSemaphore(value: 0)
        let reply = Mutex<Reply?>(nil)
        Task { @MainActor in
            let answer = await answer(words)
            reply.withLock { $0 = answer }
            answered.signal()
        }
        answered.wait()
        guard let data = try? JSONEncoder().encode(reply.withLock(\.self)) else { return }
        try? write(data, to: connection)
    }

    private static func open() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.system("socket", code: errno) }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        // Without this, writing to a client that went away would end the app.
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return descriptor
    }

    private static func setTimeout(_ descriptor: Int32, seconds: Int) throws {
        var limit = timeval(tv_sec: seconds, tv_usec: 0)
        for option in [SO_RCVTIMEO, SO_SNDTIMEO] {
            guard setsockopt(descriptor, SOL_SOCKET, option, &limit, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
                throw Failure.system("setsockopt", code: errno)
            }
        }
    }

    private static func withAddress(_ url: URL, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(url.path.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.pathTooLong(url.path) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    private static func write(_ data: Data, to descriptor: Int32) throws {
        var rest = data[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            guard count > 0 else {
                if count < 0 && errno == EINTR { continue }
                throw Failure.system("write", code: errno)
            }
            rest = rest.dropFirst(count)
        }
        shutdown(descriptor, SHUT_WR)
    }

    /// Reads until the other side is done. Gives nil after a timeout, an error or a message that is too large.
    private static func read(from descriptor: Int32) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count <= largestMessage {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            data.append(contentsOf: buffer[..<count])
        }
        return nil
    }
}
