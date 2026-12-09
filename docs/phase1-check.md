# Phase 1 manual check (P1-13)

Run against a real Atlassian Cloud account with `scripts/run-dev.sh`. Record the date, app
version (About screen) and the result of every item. Item 11 failing triggers the
re-evaluation condition in `docs/plan.md` 5.2 (switch to a borderless `NSPanel`).

- Date:
- Version:
- macOS:

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Sign in with a wrong token | Error message on the login screen | Not run |
| 2 | Sign in with a valid token | Notification list appears | Not run |
| 3 | Menu bar count | Equals the number of rows | Not run |
| 4 | Click a row | Browser opens the page, row disappears, read on the web | Not run |
| 5 | Read button | Row fades out (350 ms), read on the web | Not run |
| 6 | Mark a grouped notification as read | Whole group is read on the web | Not run |
| 7 | Turn Wi-Fi off, then on | Offline icon, then automatic recovery | Not run |
| 8 | Close and reopen the lid | Refresh right after wake | Not run |
| 9 | Restart the app | List loads without re-entering the token; no banner at launch | Not run |
| 10 | Delete the Keychain item in Keychain Access | Invalid credentials screen | Not run |
| 11 | Typing and focus inside the popover | No lost keystrokes or focus problems | Not run |
| 12 | `ps -o rss= -p <pid>` | Record the value | Not run |

## Notes

- Automated checks done during implementation: `codesign --verify --deep --strict dist/Atlarm.app`
  passes, the app runs as `UIElement` (no Dock icon), and the DMG passes `hdiutil verify`.
- RSS right after launch with no account and the popover never opened was about 76 MB
  (one sample, debug build). This is not the item 12 condition.
