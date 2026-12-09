import AppKit

/// The app's main menu. An accessory app never shows it, but AppKit sends Cmd+X/C/V/A/Z,
/// Cmd+W and Cmd+Q through its key equivalents. Without it, pasting the API token into the
/// sign-in form and closing the window with Cmd+W do not work.
@MainActor
public enum MainMenu {
    public static func make(appName: String) -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: appName)
        app.addItem(
            withTitle: String(format: NSLocalizedString("Quit %@", bundle: .main, comment: "Menu item"), appName),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, to: main)

        let edit = NSMenu(title: NSLocalizedString("Edit", bundle: .main, comment: "Menu"))
        edit.addItem(withTitle: NSLocalizedString("Undo", bundle: .main, comment: "Menu item"),
                     action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: NSLocalizedString("Redo", bundle: .main, comment: "Menu item"),
                                action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: NSLocalizedString("Cut", bundle: .main, comment: "Menu item"),
                     action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: NSLocalizedString("Copy", bundle: .main, comment: "Menu item"),
                     action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: NSLocalizedString("Paste", bundle: .main, comment: "Menu item"),
                     action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: NSLocalizedString("Select All", bundle: .main, comment: "Menu item"),
                     action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, to: main)

        let window = NSMenu(title: NSLocalizedString("Window", bundle: .main, comment: "Menu"))
        window.addItem(withTitle: NSLocalizedString("Close", bundle: .main, comment: "Menu item"),
                       action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: NSLocalizedString("Minimize", bundle: .main, comment: "Menu item"),
                       action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        add(window, to: main)

        return main
    }

    private static func add(_ submenu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        main.addItem(item)
    }
}
