# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).
Korean version: [CHANGELOG.md](CHANGELOG.md)

## [Unreleased]

### Added

- Menu bar icon with the unread notification count. Right-click menu with About and Quit
- Sign in with an Atlassian account e-mail and API token. The token is stored in the macOS Keychain
- Notification list with actor, message, time, product and grouped-update summary. All pages are fetched
- Clicking a notification opens it in the browser and marks it as read. Per-row read button. If the server rejects the change, the row is restored with a warning
- Checks for new notifications every 60 seconds, and right away after waking from sleep, unlocking the screen or reconnecting to the network
- macOS notifications for new notifications. Existing notifications are not announced right after launch
- Dedicated screens for offline, invalid credentials, rate limiting and other errors
- About screen with the version and the non-affiliation disclaimer
- English and Korean user interface
- App bundle script (`scripts/bundle.sh`) and DMG script (`scripts/make-dmg.sh`). The version comes from git tags
