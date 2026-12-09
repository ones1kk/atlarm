import Foundation

/// Drives `NotificationStore.refresh()` every 60 seconds (plan 8.6).
///
/// - Uses `ContinuousClock`, so time asleep counts and a wake-up leads straight to a refresh.
/// - A network error is retried once after 30 seconds; 5xx waits for the next cycle and
///   429 is handled per account by the store.
/// - `triggerNow()` cuts the current wait short. It is ignored while a refresh is running.
@MainActor
public final class PollingScheduler {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    public static let interval: Duration = .seconds(60)
    public static let retryDelay: Duration = .seconds(30)

    /// Sleeps on the continuous clock with tolerance so the system can coalesce wake-ups.
    public static let continuousSleep: Sleep = { duration in
        try await ContinuousClock().sleep(for: duration, tolerance: .seconds(5))
    }

    private let sleep: Sleep
    private let refresh: @MainActor () async -> RefreshOutcome
    private var loopTask: Task<Void, Never>?
    private var loopID = 0
    /// ID of the loop that is currently waiting, if any.
    private var waitingLoopID: Int?

    public init(sleep: @escaping Sleep = PollingScheduler.continuousSleep, refresh: @escaping @MainActor () async -> RefreshOutcome) {
        self.sleep = sleep
        self.refresh = refresh
    }

    public var isRunning: Bool { loopTask != nil }

    public func start() {
        guard loopTask == nil else { return }
        startLoop()
    }

    public func stop() {
        loopTask?.cancel()
        loopTask = nil
        waitingLoopID = nil
    }

    /// Refreshes right away when the loop is waiting. Does nothing while a refresh runs or
    /// when the scheduler is stopped.
    public func triggerNow() {
        guard loopTask != nil, waitingLoopID == loopID else { return }
        // Cancelling only ever interrupts a sleep, never an in-flight request.
        loopTask?.cancel()
        startLoop()
    }

    /// True when the last successful refresh is older than one interval (or never happened).
    public static func isStale(lastSuccess: Date?, now: Date) -> Bool {
        guard let lastSuccess else { return true }
        return now.timeIntervalSince(lastSuccess) > 60
    }

    private func startLoop() {
        loopID += 1
        let id = loopID
        waitingLoopID = nil
        loopTask = Task { [weak self] in await self?.run(id: id) }
    }

    private func run(id: Int) async {
        while !Task.isCancelled {
            let outcome = await refresh()
            if Task.isCancelled { return }
            if outcome.hadNetworkError {
                guard await wait(Self.retryDelay, id: id) else { return }
                _ = await refresh()
                if Task.isCancelled { return }
            }
            guard await wait(Self.interval, id: id) else { return }
        }
    }

    /// Returns false when the loop was cancelled while waiting.
    private func wait(_ duration: Duration, id: Int) async -> Bool {
        waitingLoopID = id
        defer { if waitingLoopID == id { waitingLoopID = nil } }
        do {
            try await sleep(duration)
        } catch {
            return false
        }
        return !Task.isCancelled
    }
}
