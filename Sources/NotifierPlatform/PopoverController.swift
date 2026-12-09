import AppKit

/// Hosts the app's content in an `NSPopover` under the status item (plan 8.3).
///
/// The public surface is `toggle()`, `show()`, `close()` and `isShown` so that switching to a
/// borderless `NSPanel` later only touches this file.
@MainActor
public final class PopoverController: NSObject, NSPopoverDelegate {
    public static let contentSize = NSSize(width: 420, height: 560)

    private let popover = NSPopover()
    private let anchor: @MainActor () -> NSView?
    private let makeContent: @MainActor () -> NSViewController
    private let onShow: @MainActor () -> Void
    private let onClose: @MainActor () -> Void

    public init(
        anchor: @escaping @MainActor () -> NSView?,
        makeContent: @escaping @MainActor () -> NSViewController,
        onShow: @escaping @MainActor () -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.anchor = anchor
        self.makeContent = makeContent
        self.onShow = onShow
        self.onClose = onClose
        super.init()
        popover.contentSize = Self.contentSize
        popover.animates = true
        // keepWindowOnBlur arrives in Phase 2; until then the popover closes on outside clicks.
        popover.behavior = .transient
        popover.delegate = self
    }

    public var isShown: Bool { popover.isShown }

    public func toggle() {
        isShown ? close() : show()
    }

    public func show() {
        guard !popover.isShown, let anchor = anchor() else { return }
        // The content controller is created on first open and kept afterwards.
        if popover.contentViewController == nil {
            popover.contentViewController = makeContent()
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    public func close() {
        popover.performClose(nil)
    }

    public func popoverDidShow(_ notification: Notification) {
        onShow()
    }

    public func popoverDidClose(_ notification: Notification) {
        onClose()
    }
}
