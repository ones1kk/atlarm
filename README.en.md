English | [한국어](README.md)

# Atlarm

Native macOS menu bar app for Jira & Confluence notifications.

> **Status:** early development. Usable for one account, but features and settings are still
> missing and may change.

Atlarm shows your Atlassian Cloud notifications (Jira, Confluence) in the macOS menu bar.
It is a lightweight native (Swift/SwiftUI) alternative to Electron-based notifiers,
with feature parity with [Atlassify](https://github.com/setchy/atlassify) as the first goal.

## Features

Available now:

- Unread notification count in the menu bar
- Notification list with actor, message, time, product and a summary for grouped updates
- Click a notification to open it in the browser and mark it as read. Per-row read button
- Checks every 60 seconds, and right away after waking from sleep, unlocking the screen or
  reconnecting to the network
- macOS notifications for new notifications
- Sign in with the Atlassian site address (`your-site.atlassian.net`), account e-mail and API token. The token is stored in the macOS Keychain
- English and Korean user interface

Planned:

- Show read notifications too and mark them as unread
- Filters (product, category, read state, actors, engagement)
- Settings screen, grouping by product
- Multiple accounts
- Global shortcut, launch at login, notification sound

See [CHANGELOG.en.md](CHANGELOG.en.md) for what has changed.

## Requirements

- macOS 14 or later
- Atlassian Cloud account and an [API token](https://id.atlassian.com/manage-profile/security/api-tokens)
- The address of your Atlassian site (e.g. `your-site.atlassian.net`)

## Installation

See [docs/INSTALL.en.md](docs/INSTALL.en.md) for installing from the DMG, the Gatekeeper warning
(the app is not notarized yet), creating an API token, first sign-in and uninstalling.

## Building from source

Requires the Xcode Command Line Tools (`xcode-select --install`). Xcode itself is not needed.

```sh
git clone https://github.com/ones1kk/atlarm.git
cd atlarm

swift build                     # build
swift test                      # run the tests
./scripts/bundle.sh release     # dist/Atlarm.app
./scripts/make-dmg.sh           # dist/Atlarm-<version>.dmg
```

`./scripts/run-dev.sh` rebuilds a debug bundle and relaunches it. The version comes from git tags
(`vX.Y.Z`). See [scripts/README.md](scripts/README.md) for details on each script.

An app built on your own Mac is not quarantined, so it opens without the Gatekeeper warning. Copy
`dist/Atlarm.app` to `/Applications` to install it.

## Development

See [docs/plan.md](docs/plan.md) for the design and roadmap, and
[docs/phase1-check.md](docs/phase1-check.md) for the Phase 1 manual checklist.

## Acknowledgements

The notification API usage is based on [Atlassify](https://github.com/setchy/atlassify) (MIT).
See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Disclaimer

Atlarm is an independent open-source project. It is not affiliated with, endorsed by,
or sponsored by Atlassian. Atlassian, Jira and Confluence are trademarks of
Atlassian Pty Ltd, used here only to describe compatibility.

## License

[MIT](LICENSE)
