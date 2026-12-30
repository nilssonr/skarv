import Foundation

/// Makes sure that only one copy of skarv runs per user. macOS releases the lock when the process
/// ends, also after a crash.
public final class InstanceLock {
    public enum Failure: LocalizedError, Equatable {
        case alreadyRunning
        case system(code: Int32, path: String)

        public var errorDescription: String? {
            switch self {
            case .alreadyRunning: "already running"
            case .system(let code, let path): "can't lock \(path): \(String(cString: strerror(code)))"
            }
        }
    }

    private let file: FileHandle

    init(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Failure.system(code: errno, path: url.path) }
        file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            throw errno == EWOULDBLOCK ? Failure.alreadyRunning : Failure.system(code: errno, path: url.path)
        }
    }

    deinit {
        // Closing the file isn't enough: a program that is being started has a copy of it for a moment.
        flock(file.fileDescriptor, LOCK_UN)
    }
}
