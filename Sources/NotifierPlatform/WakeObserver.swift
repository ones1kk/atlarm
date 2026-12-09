import AppKit

/// Calls back when the Mac wakes from sleep, the user session becomes active again, or the
/// screen is unlocked (plan 8.6). Each of these should trigger an immediate refresh.
@MainActor
public final class WakeObserver {
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private let onWake: @MainActor () -> Void

    public init(onWake: @escaping @MainActor () -> Void) {
        self.onWake = onWake
    }

    public func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didWakeNotification)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification)
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"))
    }

    public func stop() {
        for (center, token) in tokens { center.removeObserver(token) }
        tokens = []
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onWake() }
        }
        tokens.append((center, token))
    }
}
