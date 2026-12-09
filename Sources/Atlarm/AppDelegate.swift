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
    // The window has its own route so the popover and the window can show different screens.
    private var windowNavigation = NavigationModel()
    private var scheduler: PollingScheduler!
    private var statusItem: StatusItemController!
    private var popover: PopoverController!
    private var mainWindow: MainWindowController!
    private var networkMonitor: NetworkMonitor!
    private var wakeObserver: WakeObserver!
    private var presenter: (any NotificationPresenting)!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundleID = Bundle.main.bundleIdentifier
        let appName = AppInfo.name
        let client = AtlassianClient()
        NSApp.mainMenu = MainMenu.make(appName: appName)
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
            onShow: { [weak self] in self?.contentDidShow() },
            onClose: { [weak self] in self?.navigation.reset() })

        mainWindow = MainWindowController(
            title: appName,
            makeContent: { [unowned self] in
                NSHostingController(rootView: RootView(
                    accounts: accountStore, store: notificationStore, navigation: windowNavigation, actions: actions))
            },
            onShow: { [weak self] in self?.contentDidShow() },
            onClose: { [weak self] in self?.windowNavigation.reset() })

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

        if MainWindowPolicy.showsAtLaunch(accountCount: accountStore.accounts.count) {
            mainWindow.show()
        }
    }

    /// Opening the app again from Finder, Launchpad or Spotlight while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindow.show()
        return false
    }

    /// Closing the window leaves the app running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
        networkMonitor?.stop()
        wakeObserver?.stop()
    }

    private func contentDidShow() {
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
