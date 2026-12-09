import AppKit

/// Hosts the app's content in a regular window, so the app is usable even when the menu bar
/// item is hidden. Closing the window keeps the app running in the menu bar.
///
/// The app stays an accessory app (no Dock icon). `activate(ignoringOtherApps:)` followed by
/// `makeKeyAndOrderFront` brings the window to the front both at launch and on reopen.
@MainActor
public final class MainWindowController: NSObject, NSWindowDelegate {
    private let title: String
    private let makeContent: @MainActor () -> NSViewController
    private let onShow: @MainActor () -> Void
    private let onClose: @MainActor () -> Void
    private var window: NSWindow?

    public init(
        title: String,
        makeContent: @escaping @MainActor () -> NSViewController,
        onShow: @escaping @MainActor () -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.makeContent = makeContent
        self.onShow = onShow
        self.onClose = onClose
        super.init()
    }

    public var isShown: Bool { window?.isVisible == true }

    /// Opens the window, or brings it to the front if it is already open.
    public func show() {
        let wasShown = isShown
        let window = self.window ?? makeWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Keeps the window visible even if macOS declines the activation request.
        window.orderFrontRegardless()
        if !wasShown { onShow() }
    }

    public func close() {
        window?.performClose(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        onClose()
    }

    /// Created on first open and kept afterwards, like the popover content.
    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: makeContent())
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        return window
    }
}
