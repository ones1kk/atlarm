import Foundation
import NotifierCore
@preconcurrency import UserNotifications

/// Shows new-notification banners through `UNUserNotificationCenter` (plan 8.7).
///
/// Only usable inside an app bundle: `UNUserNotificationCenter.current()` terminates the
/// process when there is no bundle identifier. Use `NoopNotificationPresenter` otherwise.
@MainActor
public final class UserNotificationPresenter: NSObject, NotificationPresenting {
    private let center = UNUserNotificationCenter.current()
    private let onOpenURL: @MainActor (URL) -> Void
    private let onShowApp: @MainActor () -> Void

    /// - Parameters:
    ///   - onOpenURL: banner for a single notification was clicked.
    ///   - onShowApp: banner for several notifications was clicked.
    public init(onOpenURL: @escaping @MainActor (URL) -> Void, onShowApp: @escaping @MainActor () -> Void) {
        self.onOpenURL = onOpenURL
        self.onShowApp = onShowApp
        super.init()
        center.delegate = self
    }

    public func requestAuthorization() {
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    public func present(_ content: SystemNotificationContent) {
        let body = UNMutableNotificationContent()
        body.title = content.title
        body.body = content.body
        // The app plays its own sound (Phase 2), so the banner itself is silent.
        body.sound = nil
        body.threadIdentifier = content.threadIdentifier
        if let url = content.url {
            body.userInfo = ["url": url.absoluteString]
        }
        center.add(UNNotificationRequest(identifier: content.identifier, content: body, trigger: nil))
    }

    fileprivate func handleClick(urlString: String?) {
        if let urlString, let url = NotificationLinkResolver.safeURL(urlString) {
            onOpenURL(url)
        } else {
            onShowApp()
        }
    }
}

extension UserNotificationPresenter: UNUserNotificationCenterDelegate {
    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let urlString = response.notification.request.content.userInfo["url"] as? String
        await handleClick(urlString: urlString)
    }

    /// Show banners even while the app is active.
    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
