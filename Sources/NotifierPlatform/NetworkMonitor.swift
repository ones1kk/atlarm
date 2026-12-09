import Foundation
import Network

/// Reports connectivity changes from `NWPathMonitor` on the main actor.
@MainActor
public final class NetworkMonitor {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")
    public private(set) var isOnline = true
    private let onChange: @MainActor (Bool) -> Void

    /// `onChange` is called with the new state whenever it flips.
    public init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
    }

    public func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.update(online) }
        }
        monitor.start(queue: queue)
    }

    public func stop() {
        monitor.cancel()
    }

    private func update(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        onChange(online)
    }
}
