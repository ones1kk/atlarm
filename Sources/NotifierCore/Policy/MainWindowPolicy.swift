import Foundation

/// When the app opens its main window instead of waiting in the menu bar.
///
/// The menu bar item can be hidden (a crowded menu bar, the notch, or the macOS menu bar
/// settings), so the sign-in form must not be reachable only through it. Opening the app again
/// from Finder, Launchpad or Spotlight always opens the window.
public enum MainWindowPolicy {
    /// At launch the window opens only when no account is signed in yet.
    public static func showsAtLaunch(accountCount: Int) -> Bool {
        accountCount == 0
    }
}
