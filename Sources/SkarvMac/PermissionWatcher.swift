import Foundation

/// Tells when the permission changes while skarv runs. macOS has no documented event for it, so this
/// checks once a second, which takes well under a millisecond.
@MainActor
final class PermissionWatcher {
    private(set) var permission: Permission
    private let read: () -> Permission
    private let onChange: (Permission) -> Void
    private var timer: Timer?

    init(read: @escaping () -> Permission = { .current }, onChange: @escaping (Permission) -> Void) {
        self.read = read
        self.onChange = onChange
        permission = read()
    }

    /// Reports the current permission right away, and every change after that.
    func start() {
        onChange(permission)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func check() {
        let now = read()
        guard now != permission else { return }
        permission = now
        onChange(now)
    }
}
