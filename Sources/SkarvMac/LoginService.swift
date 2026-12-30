import Foundation
import ServiceManagement

/// Lets macOS start skarv at login, and again after a crash.
public enum LoginService {
    static let label = "dev.robinnilsson.skarv"

    enum Failure: LocalizedError {
        case notInApp
        case stillRunning
        case notRestarted(String)
        /// Only after `quitRunning`.
        case refused(String)

        var errorDescription: String? {
            switch self {
            case .notInApp: "this only works with the command inside skarv.app"
            case .stillRunning: "the running skarv didn't quit"
            case .notRestarted(let reason): "can't start the command inside skarv.app: \(reason)"
            case .refused(let reason): "macOS refused it: \(reason). skarv isn't running now. Open skarv.app to start it"
            }
        }
    }

    /// True if macOS started this process as the service.
    public static var isThisProcess: Bool { ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label }

    /// Gives a text for the user.
    public static func install() throws -> String {
        let service = try service()
        // One that was started by hand would keep the service from running.
        try quitRunning()
        if service.status == .enabled { try remove(service) }
        do {
            try service.register()
        } catch {
            guard service.status == .requiresApproval else { throw Failure.refused(error.localizedDescription) }
        }
        guard service.status != .requiresApproval else {
            SMAppService.openSystemSettingsLoginItems()
            return "Allow skarv in System Settings, under General > Login Items & Extensions. It starts as soon as you do"
        }
        return "skarv is running, and starts at login and after a crash"
    }

    public static func uninstall() throws -> String {
        let service = try service()
        guard service.status != .notRegistered, service.status != .notFound else { return "skarv didn't start at login" }
        // macOS would stop it too, but this way it ends normally.
        try quitRunning()
        try remove(service)
        return "skarv doesn't start at login anymore, and isn't running now. Open skarv.app to start it"
    }

    private static func service() throws -> SMAppService {
        if Bundle.main.bundleIdentifier != label { try restartInApp() }
        return SMAppService.agent(plistName: "\(label).plist")
    }

    /// Through a link macOS doesn't see which app this command belongs to.
    private static func restartInApp() throws {
        guard let path = Bundle.main.executableURL?.resolvingSymlinksInPath().path,
            path != Bundle.main.executableURL?.path, path.hasSuffix(".app/Contents/MacOS/skarv")
        else { throw Failure.notInApp }
        var arguments = ([path] + CommandLine.arguments.dropFirst()).map { strdup($0) } + [nil]
        execv(path, &arguments)
        throw Failure.notRestarted(String(cString: strerror(errno)))
    }

    /// Waits until macOS stopped the service.
    private static func remove(_ service: SMAppService) throws {
        nonisolated(unsafe) var problem: Error?
        let done = DispatchSemaphore(value: 0)
        service.unregister { error in
            problem = error
            done.signal()
        }
        done.wait()
        if let problem { throw Failure.refused(problem.localizedDescription) }
    }

    private static func quitRunning() throws {
        var wasAsked = false
        for _ in 0..<50 {
            do {
                _ = try InstanceLock(at: SkarvApp.folder.appending(path: "lock"))
                return
            } catch InstanceLock.Failure.alreadyRunning {}
            if !wasAsked {
                do {
                    _ = try CommandSocket.send(["quit"])
                    wasAsked = true
                } catch CommandSocket.Failure.notRunning {
                    // It is still starting, and doesn't take commands yet.
                }
            }
            usleep(100_000)
        }
        throw Failure.stillRunning
    }
}
