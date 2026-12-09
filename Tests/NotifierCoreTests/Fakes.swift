import Foundation
@testable import NotifierCore

@MainActor
final class FakePresenter: NotificationPresenting {
    var presented: [SystemNotificationContent] = []
    var authorizationRequests = 0
    func requestAuthorization() { authorizationRequests += 1 }
    func present(_ content: SystemNotificationContent) { presented.append(content) }
}

@MainActor
final class FakeLinkOpener: LinkOpening {
    var opened: [(URL, Bool)] = []
    func open(_ url: URL, activate: Bool) { opened.append((url, activate)) }
}

/// Suspends callers of `wait()` until `open()` is called.
actor Latch {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var arrivals = 0

    func wait() async {
        arrivals += 1
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Yields until `condition` holds or the attempt budget runs out.
@MainActor
func eventually(_ attempts: Int = 2000, _ condition: () async -> Bool) async -> Bool {
    for _ in 0..<attempts {
        if await condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}
