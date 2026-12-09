import AppKit
import NotifierCore

/// Menu bar item: icon, unread count, left click to toggle, right click for the menu (plan 8.2).
@MainActor
public final class StatusItemController: NSObject {
    public static let autosaveName = "AtlarmStatusItem"

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: NotificationStore
    private let appName: String
    private let onToggle: @MainActor () -> Void
    private let onAbout: @MainActor () -> Void
    private let onQuit: @MainActor () -> Void

    public init(
        store: NotificationStore,
        appName: String,
        onToggle: @escaping @MainActor () -> Void,
        onAbout: @escaping @MainActor () -> Void,
        onQuit: @escaping @MainActor () -> Void
    ) {
        self.store = store
        self.appName = appName
        self.onToggle = onToggle
        self.onAbout = onAbout
        self.onQuit = onQuit
        super.init()

        // A fixed name keeps the position the user chose across launches. Set before `isVisible`,
        // which is stored under this name.
        statusItem.autosaveName = Self.autosaveName
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }
        observe()
    }

    /// The view popovers anchor to.
    public var anchorView: NSView? { statusItem.button }

    // MARK: - Rendering

    /// Re-renders whenever the store's snapshot changes, then re-registers.
    private func observe() {
        let snapshot = withObservationTracking {
            store.statusSnapshot
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        render(snapshot)
    }

    private func render(_ snapshot: StatusSnapshot) {
        guard let button = statusItem.button else { return }
        let settings = store.settings
        button.image = Self.image(for: StatusPresentation.icon(snapshot, useUnreadActiveIcon: settings.useUnreadActiveIcon))
        let title = StatusPresentation.title(snapshot, showCount: settings.showNotificationsCountInTray)
        button.title = title.isEmpty ? "" : " " + title
        let format = NSLocalizedString("%@, %lld unread notifications", bundle: .main, comment: "Status item accessibility label")
        button.setAccessibilityLabel(String(format: format, appName, snapshot.count))
    }

    static func image(for icon: StatusIcon) -> NSImage? {
        let name: String
        switch icon {
        case .idle: name = "bell"
        case .active: name = "bell.badge.fill"
        case .offline: name = "bell.slash"
        case .error: name = "exclamationmark.triangle"
        }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        if icon == .active {
            // Palette rendering: the badge layer in the accent color, the bell in the label color.
            let config = NSImage.SymbolConfiguration(paletteColors: [.controlAccentColor, .labelColor])
            let colored = image?.withSymbolConfiguration(config)
            colored?.isTemplate = false
            return colored
        }
        image?.isTemplate = true
        return image
    }

    // MARK: - Clicks

    @objc private func buttonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isMenuClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isMenuClick {
            showMenu()
        } else {
            onToggle()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let about = NSMenuItem(
            title: String(format: NSLocalizedString("About %@", bundle: .main, comment: "Menu item"), appName),
            action: #selector(aboutClicked), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: String(format: NSLocalizedString("Quit %@", bundle: .main, comment: "Menu item"), appName),
            action: #selector(quitClicked), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        // Attach the menu only for this click so that left clicks keep toggling the popover.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func aboutClicked() { onAbout() }
    @objc private func quitClicked() { onQuit() }
}
