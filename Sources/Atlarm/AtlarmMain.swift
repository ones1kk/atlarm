import AppKit

/// AppKit entry point. There is no SwiftUI `Scene`; the UI lives in a popover.
@main
struct AtlarmMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Menu bar only: no Dock icon even when run without the bundle's LSUIElement.
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
