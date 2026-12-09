import Foundation
import Testing
@testable import NotifierCore

/// Records requested sleeps. Returns immediately for the first `freeSleeps`, then blocks
/// until cancelled.
final class FakeSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var _durations: [Duration] = []
    private var free: Int
    var durations: [Duration] { lock.withLock { _durations } }

    init(freeSleeps: Int) { free = freeSleeps }

    func allow(_ more: Int) { lock.withLock { free += more } }

    var sleep: PollingScheduler.Sleep {
        { [self] duration in
            let blocks = lock.withLock { () -> Bool in
                _durations.append(duration)
                if free > 0 { free -= 1; return false }
                return true
            }
            if blocks {
                // Wait until the scheduler cancels this sleep.
                while true {
                    try Task.checkCancellation()
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
        }
    }
}

@MainActor
@Suite("PollingScheduler")
struct PollingSchedulerTests {
    @Test("Refreshes, then waits 60 s between cycles")
    func cycle() async {
        let sleeper = FakeSleeper(freeSleeps: 2)
        var refreshes = 0
        let scheduler = PollingScheduler(sleep: sleeper.sleep) {
            refreshes += 1
            return RefreshOutcome(didRun: true, hadNetworkError: false)
        }
        scheduler.start()
        let done = await eventually { sleeper.durations.count == 3 }
        #expect(done)
        #expect(refreshes == 3)
        #expect(sleeper.durations == [.seconds(60), .seconds(60), .seconds(60)])
        scheduler.stop()
    }

    @Test("A network error is retried once after 30 s")
    func retry() async {
        let sleeper = FakeSleeper(freeSleeps: 2)
        var refreshes = 0
        let scheduler = PollingScheduler(sleep: sleeper.sleep) {
            refreshes += 1
            // Every refresh fails: the retry happens only once per cycle.
            return RefreshOutcome(didRun: true, hadNetworkError: true)
        }
        scheduler.start()
        let done = await eventually { sleeper.durations.count == 3 }
        #expect(done)
        #expect(sleeper.durations == [.seconds(30), .seconds(60), .seconds(30)])
        #expect(refreshes == 3)
        scheduler.stop()
    }

    @Test("triggerNow cuts the wait short")
    func trigger() async {
        let sleeper = FakeSleeper(freeSleeps: 0)
        var refreshes = 0
        let scheduler = PollingScheduler(sleep: sleeper.sleep) {
            refreshes += 1
            return RefreshOutcome(didRun: true, hadNetworkError: false)
        }
        scheduler.start()
        let waiting = await eventually { sleeper.durations.count == 1 }
        #expect(waiting)
        #expect(refreshes == 1)

        scheduler.triggerNow()
        let again = await eventually { refreshes == 2 && sleeper.durations.count == 2 }
        #expect(again)
        scheduler.stop()
    }

    @Test("triggerNow is ignored while refreshing and when stopped")
    func triggerIgnored() async {
        let sleeper = FakeSleeper(freeSleeps: 0)
        let latch = Latch()
        var refreshes = 0
        let scheduler = PollingScheduler(sleep: sleeper.sleep) {
            refreshes += 1
            await latch.wait()
            return RefreshOutcome(didRun: true, hadNetworkError: false)
        }
        scheduler.triggerNow()
        #expect(refreshes == 0)

        scheduler.start()
        let inRefresh = await eventually { await latch.arrivals == 1 }
        #expect(inRefresh)
        scheduler.triggerNow()
        await latch.open()
        let waiting = await eventually { sleeper.durations.count == 1 }
        #expect(waiting)
        #expect(refreshes == 1)
        scheduler.stop()
    }

    @Test("Staleness")
    func stale() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(PollingScheduler.isStale(lastSuccess: nil, now: now))
        #expect(PollingScheduler.isStale(lastSuccess: now.addingTimeInterval(-61), now: now))
        #expect(!PollingScheduler.isStale(lastSuccess: now.addingTimeInterval(-30), now: now))
    }
}
