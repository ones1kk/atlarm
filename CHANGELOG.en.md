# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).
Korean version: [CHANGELOG.md](CHANGELOG.md)

## [Unreleased]

### Added

- Menu bar icon with the unread notification count. Right-click menu with About and Quit
- Sign in with the Atlassian site address (`your-site.atlassian.net`), account e-mail and API token. The token is stored in the macOS Keychain.
  Fetching and marking notifications are always routed to that site; some sites return no notifications otherwise
- Notification list with actor, message, time, product and grouped-update summary. All pages are fetched
- Clicking a notification opens it in the browser and marks it as read. Per-row read button. If the server rejects the change, the row is restored with a warning
- Checks for new notifications every 60 seconds, and right away after waking from sleep, unlocking the screen or reconnecting to the network
- macOS notifications for new notifications. Existing notifications are not announced right after launch
- Dedicated screens for offline, invalid credentials, rate limiting and other errors
- About screen with the version and the non-affiliation disclaimer
- English and Korean user interface
- App bundle script (`scripts/bundle.sh`) and DMG script (`scripts/make-dmg.sh`). The version comes from git tags
- Accounts saved without a site show a "Site address needed" screen that asks to sign in again
- A sign-in window opens at launch when no account is signed in, and opening the app again from Finder or Launchpad while it runs opens a window with the same content.
  The app stays usable when the menu bar icon is hidden. Closing the window keeps the app running in the menu bar
- Editing shortcuts such as Cmd+C and Cmd+V in text fields, and Cmd+W to close the window
- Mentions and comments are recognized from the notification type fields before the message text, so this also works for accounts in other languages (the filter screen comes in Phase 2)

### Fixed

- `scripts/api-spike.sh`: G3 is FAIL instead of SKIP when the unscoped fetch is empty and only the routed fetch returns notifications
