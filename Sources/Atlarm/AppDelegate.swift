import AppKit
import NotifierCore
import NotifierPlatform
import NotifierUI
import SwiftUI

/// Creates the objects and wires them together. No logic lives here.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let fallbackBundleID = "io.github.ones1kk.atlarm"

    private var accountStore: AccountStore!
    private var notificationStore: NotificationStore!
    private var navigation = NavigationModel()
    private var scheduler: PollingScheduler!
    private var statusItem: StatusItemController!
    private var popover: PopoverController!
    private var networkMonitor: NetworkMonitor!
    private var wakeObserver: WakeObserver!
    private var presenter: (any NotificationPresenting)!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundleID = Bundle.main.bundleIdentifier
        let appName = AppInfo.name
        let client = AtlassianClient()
        let linkOpener = WorkspaceLinkOpener()

        accountStore = AccountStore(
            client: client,
            tokenStore: KeychainTokenStore(service: bundleID ?? Self.fallbackBundleID),
            storage: UserDefaults.standard)

        // UNUserNotificationCenter terminates processes without a bundle (`swift run`).
        if bundleID != nil {
            presenter = UserNotificationPresenter(
                onOpenURL: { [weak self] url in
                    self?.popover.close()
                    linkOpener.open(url, activate: true)
                },
                onShowApp: { [weak self] in self?.popover.show() })
        } else {
            presenter = NoopNotificationPresenter()
        }

        notificationStore = NotificationStore(
            accountStore: accountStore, client: client, presenter: presenter,
            linkOpener: linkOpener, appName: appName)

        scheduler = PollingScheduler { [weak self] in
            await self?.notificationStore.refresh() ?? .skipped
        }

        let actions = AppActions(
            refresh: { [weak self] in self?.refreshNow() },
            didLogin: { [weak self] in self?.didLogin() },
            quit: { NSApp.terminate(nil) })

        popover = PopoverController(
            anchor: { [weak self] in self?.statusItem.anchorView },
            makeContent: { [unowned self] in
                NSHostingController(rootView: RootView(
                    accounts: accountStore, store: notificationStore, navigation: navigation, actions: actions))
            },
            onShow: { [weak self] in self?.popoverDidShow() },
            onClose: { [weak self] in self?.navigation.reset() })

        statusItem = StatusItemController(
            store: notificationStore,
            appName: appName,
            onToggle: { [weak self] in self?.popover.toggle() },
            onAbout: { [weak self] in
                self?.navigation.route = .about
                self?.popover.show()
            },
            onQuit: { NSApp.terminate(nil) })

        networkMonitor = NetworkMonitor { [weak self] online in
            guard let self else { return }
            notificationStore.isOnline = online
            if online { scheduler.triggerNow() }
        }
        wakeObserver = WakeObserver { [weak self] in self?.scheduler.triggerNow() }

        networkMonitor.start()
        wakeObserver.start()
        scheduler.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
        networkMonitor?.stop()
        wakeObserver?.stop()
    }

    private func popoverDidShow() {
        if PollingScheduler.isStale(lastSuccess: notificationStore.lastSuccessfulRefresh, now: Date()) {
            scheduler.triggerNow()
        }
    }

    private func refreshNow() {
        if scheduler.isRunning {
            scheduler.triggerNow()
        } else {
            Task { await notificationStore.refresh() }
        }
    }

    private func didLogin() {
        notificationStore.accountsDidChange()
        // Ask for notification permission only after the first successful login.
        notificationStore.requestNotificationAuthorization()
        refreshNow()
    }
}
