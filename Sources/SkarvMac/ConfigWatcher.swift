import Foundation
import SkarvCore

/// The settings in use, and what is wrong with the file if it can't be used.
struct LoadedConfig {
    /// The defaults until a file could be used.
    private(set) var config = Config()
    private(set) var failure: ConfigFile.Failure?
    private(set) var isFromFile = false

    /// What the user must know. A missing file is no problem, because skarv also works without one.
    var problem: String? {
        switch failure {
        case nil, .missing: nil
        case let failure?: "\(failure). Correct it and save the file. Until then skarv uses \(source)."
        }
    }

    var source: String { isFromFile ? "the settings from before" : "the default settings" }

    /// With a mistake in the file, the settings from before stay.
    mutating func take(_ result: Result<Config, ConfigFile.Failure>) {
        switch result {
        case .success(let new):
            config = new
            failure = nil
            isFromFile = true
        case .failure(let new):
            failure = new
        }
    }
}

/// Reads the config file again when it was saved. This looks at the file itself instead of waiting for file events,
/// because those are lost with symbolic links and with editors that replace the file.
@MainActor
final class ConfigWatcher {
    private(set) var loaded = LoadedConfig()
    var onChange: (LoadedConfig) -> Void = { _ in }
    private let file: ConfigFile
    private var used: Version?
    private var seen: Version?
    private var timer: Timer?
    private static let interval = 0.4

    private struct Version: Equatable {
        var device: dev_t
        var number: ino_t
        var size: off_t
        /// When the file or its permissions changed. The time of the last save doesn't show a `chmod`.
        var seconds: Int
        var nanoseconds: Int

        /// Follows symbolic links. Gives nil if there is no file.
        init?(of url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            device = info.st_dev
            number = info.st_ino
            size = info.st_size
            seconds = info.st_ctimespec.tv_sec
            nanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    init(_ file: ConfigFile) {
        self.file = file
        used = Version(of: file.url)
        seen = used
        read()
    }

    func start() {
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Reads the file if it changed, but only when it is the same as at the last check. Otherwise it may be half saved.
    func check() {
        let version = Version(of: file.url)
        defer { seen = version }
        guard version != used, version == seen else { return }
        used = version
        read()
        onChange(loaded)
    }

    private func read() {
        loaded.take(Result { () throws(ConfigFile.Failure) in try file.read() })
        if let failure = loaded.failure {
            SkarvApp.log.notice("Config: \(failure, privacy: .public)")
        } else {
            SkarvApp.log.notice("Config: read")
        }
    }
}
