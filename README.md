# Atlarm

Native macOS menu bar app for Jira & Confluence notifications.

> **Status:** early development. Not ready for use yet.

Atlarm shows your Atlassian Cloud notifications (Jira, Confluence) in the macOS menu bar.
It is a lightweight native (Swift/SwiftUI) alternative to Electron-based notifiers,
with feature parity with [Atlassify](https://github.com/setchy/atlassify) as the first goal.

## Planned features

- Unread notifications in the menu bar, open in browser on click
- Mark as read / unread
- macOS system notifications
- Filters (product, category, read state, actors, engagement)
- Multiple accounts
- Global shortcut, launch at login

## Requirements

- macOS 14 or later
- Atlassian Cloud account and an [API token](https://id.atlassian.com/manage-profile/security/api-tokens)

## Development

See [docs/plan.md](docs/plan.md) (Korean) for the design and roadmap.

## Acknowledgements

The notification API usage is based on [Atlassify](https://github.com/setchy/atlassify) (MIT).
See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Disclaimer

Atlarm is an independent open-source project. It is not affiliated with, endorsed by,
or sponsored by Atlassian. Atlassian, Jira and Confluence are trademarks of
Atlassian Pty Ltd, used here only to describe compatibility.

## License

[MIT](LICENSE)
