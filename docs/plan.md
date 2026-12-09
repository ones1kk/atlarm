# Native macOS menu bar notification app: design and implementation plan

- Written: 2026-12-09
- Target: a native Swift/SwiftUI app that replaces an Electron-based Atlassify fork
- Reference source: `setchy/atlassify` commit `dd258dda964a937559343a2e613c4ed8ea90c565` (2026-12-06, v3.17.4, MIT)
- Name: **Atlarm** (atla + alarm, final. Designed so that a rename only touches the executable target name, the bundle id and the Keychain service)
- In this document, "verified" means the source file was read directly or the thing was run on this Mac; "unverified" means it was not.

---

## 0. Prerequisites (the design falls apart if these are not met)

| ID | Prerequisite | Status | If not met |
|---|---|---|---|
| PRE-1 | The `notifications` queries and mutations at `https://home.atlassian.com/gateway/api/graphql` still work with an Atlassian API token (Basic auth) | **Verified** for queries with an unscoped token (G1 passed 2026-12-09, `docs/api-spike-result.md`). Mutations not yet run (G4) | The whole design is void. The Atlassify maintainer recorded that OAuth 3LO "is not properly supported for notifications" (issues #129, #1077). An alternative auth path would have to be researched again |
| PRE-2 | Final app name | User decision needed | The bundle id, Keychain service and repository name are tied to the name. Decide before the first Phase 1 task (P1-1) |
| PRE-3 | Whether to join the Apple Developer Program (USD 99 per year) | User decision needed. This Mac has 0 code signing certificates (verified: `security find-identity -v -p codesigning`) | Needed only in Phase 3. Without it notarization is impossible → go with option B in 9.3 (install from source) |

Phases 0 to 2 can proceed as soon as PRE-1 and PRE-2 are resolved.

### Development environment on this Mac (verified)

- macOS 27.2.1, Apple Silicon (arm64)
- No Xcode. Command Line Tools only: Swift 6.0.3, SDK `MacOSX15.2.sdk`, `notarytool` and `stapler` present, no `actool` (asset catalog compiler), no XCTest, Swift Testing (`Testing.framework`) present
- No `gh`, `xcodegen` or `create-dmg`. Homebrew is installed
- Verified directly in this environment: a SwiftPM package (`swift-tools-version: 6.0`, `.macOS(.v14)`) with an executable target that uses `NSStatusItem` + `NSPopover` + SwiftUI (`onKeyPress`, `@Observable`) + `SMAppService` + `Carbon.HIToolbox` + `Network` builds, and Swift Testing + `URLProtocol` stub tests pass
- Repository precedent: the author's other SwiftPM macOS app — SwiftPM executable target + library targets, `.macOS(.v14)`, no Xcode project. This plan follows the same approach

---

## 1. Goals and scope

### Goals

1. Replace the Electron app (4 processes, about 131 MB RSS in total — figure provided by the user) with a single-process native app.
   - Measure: `ps -o rss= -p <pid>` at or below 60 MB, 10 minutes after closing the popover. This is a target set before measuring (estimate)
2. Reach feature parity with Atlassify v3.17.4 (the table in section 3 is the reference).
3. Put no company-specific information (host names, settings, branding) anywhere in code, configuration, test fixtures or documents.

### Out of scope (outside the request. Not designed)

- Windows and Linux support
- Atlassian Data Center/Server (Atlassify supports Cloud only as well)
- Anonymous usage analytics (Aptabase in Atlassify). Not included
- Features that exist only in the current fork. Without the fork's source there is no way to know what they are (**unverified**). If the user relies on fork-only behavior, get a list before Phase 2 starts
- Mac App Store distribution
- Rendering the notification body (ADF document). Atlassify does not show it either

---

## 2. API specification extracted from the Atlassify source (verified)

The full queries are in **Appendix A**. Implementers copy the strings in Appendix A as is.

### 2.1 Endpoints and authentication

Source: `src/renderer/utils/api/request.ts`, `src/renderer/utils/system/links.ts`

| Item | Value |
|---|---|
| GraphQL | `POST https://home.atlassian.com/gateway/api/graphql` |
| Jira REST | `GET https://api.atlassian.com/ex/jira/{cloudId}/rest/api/3/project/{projectKey}` |
| Request body (GraphQL) | `{"query": "<document string>", "variables": { ... }}` |
| `Authorization` | `Basic ` + base64(`{username}:{token}`). username is the Atlassian account e-mail |
| `Accept` | `application/json` |
| `Content-Type` | `application/json` |
| `Cache-Control` | `no-cache` |

No other headers (`X-ExperimentalApi` etc.) are sent. GraphQL and REST use the same headers.

Note: the official Atlassian documentation points to `https://{subdomain}.atlassian.net/gateway/api/graphql` for API token use. Atlassify uses the site-independent `home.atlassian.com`. This plan follows Atlassify, and Phase 0 calls both endpoints and records the differences.

### 2.2 Calls

Source: `src/renderer/utils/api/client.ts`, `client.graphql`, `collabContextRouting.ts`

| Name | Kind | variables | Used for |
|---|---|---|---|
| `Me` | query | none | Login validation, account profile refresh (hourly) |
| `MyNotifications` | query | `first: 100`, `after: <cursor or omitted>`, `flat: !groupNotificationsByTitle`, `readState: fetchOnlyUnreadNotifications ? "unread" : null`, `collabContextRoutingAri: <rule below>` | Notification list |
| `RetrieveNotificationsByGroupId` | query | `groupId`, `first: <group size>`, `readState: (same rule as above)`, `collabContextRoutingAri` | Fetch the individual IDs before marking a grouped notification as read |
| `MarkAsRead` | mutation | `notificationIDs: [String]`, `collabContextRoutingAri` | Mark as read |
| `MarkAsUnread` | mutation | `notificationIDs: [String]`, `collabContextRoutingAri` | Mark as unread |
| `RetrieveCloudIDsForHostnames` | query | `hostNames: [String]` | Host name → cloudId |
| Jira REST project | GET | path variables | Jira project type (tells JSM and JPD apart). Only `projectTypeKey` in the response is used. Values: `business`, `customer_service`, `product_discovery`, `service_desk`, `software` |
| `MarkGroupAsRead`, `MarkGroupAsUnread`, `RetrieveJiraProjectTypes` | — | — | Only defined under `experimental/`, **not used** (behavior differs per product). Not ported. The full text is in Appendix A.4 for reference only |

`collabContextRoutingAri` rule: `"ari:cloud:platform::site/{cloudId}"` when there is a cloudId; otherwise the variable is omitted entirely.

enum values: `InfluentsNotificationReadState` = `read` | `unread`, `InfluentsNotificationCategory` = `direct` | `watching`.

### 2.3 Polling and retry constants

Source: `src/renderer/constants.ts`, `client.ts`, `hooks/useNotifications.ts`, `hooks/useAccounts.ts`, `main/handlers/system.ts`

| Item | Value |
|---|---|
| Notification polling interval | 60 seconds. Continues while the window is hidden |
| Account profile refresh interval | 1 hour |
| Retry on failure | Once, after 30 seconds |
| Immediate refetch | Network restored, wake from system sleep, screen unlocked, window gains focus and the last fetch is older than 60 seconds |
| Page size | 100 (a comment says it is the upper limit enforced by the API) |
| Maximum notifications collected per account | 999 |

### 2.4 Pagination (`pagination.ts`)

For one scope (a single cloudId or no scope), pages are fetched one after another with the `after` cursor. Fetching stops when any of these holds:

1. The `nodes` of this page are empty
2. The accumulated count is 999 or more → if the page was not empty, `hasMoreNotifications = true`
3. There is no `pageInfo.endCursor`
4. `endCursor` equals the `after` just sent
5. `endCursor` is a cursor already seen

Caveats (API quirks recorded in source comments):
- `pageInfo.hasNextPage` is always `true`, even on the last page. **Do not use it to decide when to stop**
- A page with fewer than 100 items (e.g. 99) can still be followed by more pages. Do not treat a short page as the end
- If the response has `errors`, the whole fetch for that account fails as `BAD_REQUEST`

**Changed after Phase 0 (G3 failed):** every account has at least one site with a resolved cloudId (asked at sign-in, 2.16), and every fetch is routed. There is no unscoped fetch. With several sites, the scoped fetches run in parallel, one per cloudId, and are merged: deduplicate by `headNotification.notificationId` (results from later scopes win) → sort by `timestamp` descending → sum `unseenNotificationCount` → `hasMoreNotifications` is true if any is true. An account without a resolved site fails with a "site needed" error instead of fetching unscoped.

### 2.5 Response → view model (`transform.ts`)

| View model field | Source |
|---|---|
| `id` | `headNotification.notificationId` |
| `message` | `headNotification.content.message` |
| `readState` | `headNotification.readState` |
| `updatedAt` | `headNotification.timestamp` (ISO 8601) |
| `type` | `headNotification.content.type` |
| `url` | `headNotification.content.url` (nullable) |
| `path` | `headNotification.content.path[0]` (null if absent): `title`, `url`, `iconUrl` |
| `entity` | `headNotification.content.entity` (nullable): `title`, `url`, `iconUrl` |
| `category` | `headNotification.category` |
| `actor` | `headNotification.content.actor`: `displayName`, `avatarURL` |
| `product` | Result of the inference in 2.6 |
| `group` | `groupId`, `groupSize`, `additionalActors[]` |

Nullability follows the types in Appendix A.5. Only `notificationId`, `timestamp`, `readState`, `category`, `content.type`, `content.message`, `groupId` and `groupSize` are non-null.

URL used to open a notification: `entity.url` → otherwise `content.url` → otherwise `https://home.atlassian.com/notifications`.

### 2.6 Product inference (`products/inference.ts`)

Take the values of the `analyticsAttributes` entries whose key is `registrationProduct` or `subProduct`, lowercased.

| `registrationProduct` | Condition | Product |
|---|---|---|
| `bitbucket` | | bitbucket |
| `compass` | | compass |
| `confluence` | | confluence |
| `jira` | `subProduct` is `core` or `software` | jira |
| `jira` | `subProduct` is `servicedesk` | jira_service_management |
| `jira` | anything else | Jira project type lookup (below) |
| `opsgenie` | | jira_service_management |
| `people-and-teams-collective` | | teams |
| `post-office` | message equals `Rovo Dev session is waiting for your input` or contains `AI generated code` | rovo_dev |
| `post-office` | message starts with `Rovo Dev has created a pull request` | bitbucket |
| `post-office` | anything else | atlassian |
| `rovo` | | rovo |
| `team-central` | | home |
| anything else or missing | | atlassian |

Jira project type lookup: if `content.path` is empty, jira. Otherwise the host name of `path[0].url` → cloudId via `RetrieveCloudIDsForHostnames` (cached per host name) → the first piece of `path[0].title` split on `-` is taken as the project key, then the Jira REST call (cached per project key) → `product_discovery` gives jira_product_discovery, `service_desk` gives jira_service_management, anything else and every failure gives jira.

Product display names: atlassian=Atlassian, bitbucket=Bitbucket, compass=Compass, confluence=Confluence, home=Home, jira=Jira, jira_product_discovery=Jira Product Discovery, jira_service_management=Jira Service Management, rovo=Rovo Chat, rovo_dev=Rovo Dev, teams=Teams. Only bitbucket has a product home URL (`https://bitbucket.org`).

### 2.7 Per-product display rules (`products/strategies/*`)

| Rule | Default | Product exceptions |
|---|---|---|
| Body line | `entity.title` (empty string if absent) | rovo_dev: `"{message} for {last segment of the url path}"` |
| Footer line | `path.title`; the product display name if there is no path | bitbucket: `entity.url` split on `/`, segments 4 and 5 joined with `/` (workspace/repository). home: if `path.url` has the form `/(goal\|project)/{key}/about`, `"{key}{path.title}"` with the strings `Atlassian Home` and `Goals` removed |
| Avatar shape | circle | compass: square if the message contains `a scorecard` |
| Actor kind | user | rovo, rovo_dev: rovo. bitbucket: rovo if `actor.displayName` is `Rovo Dev` or the message is `Rovo Dev has created a pull request`. compass: automation if the message contains `a scorecard` |

Actor kind decision order (`filters/actor.ts`): no `actor.displayName` → automation → starts with `Automation for` → automation → the per-product rules in the table above.

### 2.8 Filters (`filters/*`)

| Filter group | Values | Decision |
|---|---|---|
| engagement | mention, comment, reaction | message contains `" mentioned "` → mention. Contains `" replied "` → comment. Matches the regex `/ reacted.+to your /` → reaction. The first match from the top wins. null if none |
| category | direct, watching | Equals `category` |
| actor | user, rovo, automation | Actor kind from 2.7 |
| readState | unread, read | Equals `readState` |
| product | The 11 products from 2.6 | Equals `product.type` |

- OR within a group, AND between groups. Empty groups are not applied
- Filters do not call the API again; they apply only to data already fetched
- The menu bar count and system notification targets are also computed from the filtered result
- The filter screen shows, for each value, how many notifications in the current data match

Caveat: the engagement decision and some rules in 2.6 and 2.7 depend on **English message strings**. Phase 0 (G5) confirmed that messages arrive in the account language. Engagement is therefore decided from `content.type` (`mentioned`) and `analyticsAttributes.messageTemplateId` (`jira-issue-mention`, `jira-issue-comment`) first, then the English rules, and is unknown (null) if neither matches. The remaining English-only rules in 2.6 and 2.7 fall back to `atlassian` / user / circle. See `docs/api-spike-result.md`.

### 2.9 Grouping and ordering (`group.ts`, `fetch.ts`)

- "Group by title" (`groupNotificationsByTitle`, on by default) is a server feature. Fetching with `flat: false` makes the server group them and return a representative notification (`headNotification`) + `groupSize` + `additionalActors`
- `groupSize > 1` means a grouped notification. The row shows `+{groupSize-1} update(s) from {additionalActors[0].displayName}` (with ` and others` appended for 2 or more actors, and `+N other update(s)` when there are no actors)
- "Group by product" (`groupNotificationsByProduct`, off by default) is a client feature. Groups follow the order in which products first appear; if `groupNotificationsByProductAlphabetically` is on, they are sorted by the product type string
- Stable display order: right after a fetch, an `order` number is assigned by account order → (product group order if product grouping is on) → server response order, and the view draws in ascending `order`. This keeps the order unchanged when items are removed or restored by read actions

### 2.10 Read actions (`hooks/useNotifications.ts`, `postProcess.ts`, `mutations.ts`)

1. All target notifications must belong to the same account
2. Update the view first (optimistic update). Cancel any fetch in progress
   - Change the `readState` of the targets
   - If the action is "read", `delayNotificationState == false` and `fetchOnlyUnreadNotifications == true`, remove them from the list right away (with a 350 ms exit animation before removal)
   - Otherwise keep them in the list (cleaned up on the next fetch)
3. Split the targets by cloudId: compare the host name of the notification `url` with the account's host name hints, case-insensitively, to find the cloudId. If none is found, Atlassify sends it unscoped; this app uses the site the notification was fetched from, then the account's first site (changed after Phase 0, so mutations are routed like fetches)
4. For each batch: a non-grouped notification contributes its own `id`, a grouped notification contributes every `notificationId` returned by `RetrieveNotificationsByGroupId(groupId, first: groupSize)` → call `MarkAsRead` or `MarkAsUnread` with all of them
5. If a batch fails, only that batch's notifications are restored to their previous state, and each gets a failure marker (warning icon + error description). Successful batches stay as they are

### 2.11 New notification detection and system notifications (`fetch.ts#getNewNotifications`, `system/native.ts`, `preload/index.ts`)

- Per account, compare with the id set of the previous fetch to find new notifications (compare on unfiltered data, then apply filters to what was found)
- 1 notification: title = `message`, body = footer line + (`": {entity.title}"` if `entity.title` exists). Clicking hides the window and opens the notification URL
- 2 or more: title = app name, body = `You have {count} notifications`. Clicking opens the window
- The system notification itself is silent; the app plays the sound separately (volume setting: 0 to 100 in steps of 10, default 20)
- No notification while fetching, on a global error, or when every account has an error
- Atlassify has no previous result on the first fetch after launch, so it treats everything as new

### 2.12 Menu bar display (`system/tray.ts`, `main/handlers/tray.ts`)

- Title (count): `"{count}"`, followed by `+` if there are more, when online, no account has an error, count > 0 and `showNotificationsCountInTray` is on
- Icon: error if any account has an error → offline if offline → active if count > 0 and `useUnreadActiveIcon` → idle otherwise (the light variant if `useAlternateIdleIcon`)
- Right-click menu: Check for updates, Show/Hide, Developer (view logs, visit repository, reset app, etc.), Visit Website, Quit

### 2.13 Error classification (`api/errors.ts`)

Offline → OFFLINE. Network error → NETWORK. GraphQL `errors` → BAD_REQUEST. HTTP 401 or 404 → BAD_CREDENTIALS. Anything else → UNKNOWN. If every account has the same error, the error is shown for the whole view; otherwise per account.

### 2.14 Keyboard shortcuts (`constants/keybindings.ts`, `hooks/useGlobalShortcuts.ts`, `hooks/useKeyboardNavigation.ts`)

Ignored while a text field has focus or while Cmd, Ctrl or Option is held. Case-insensitive.

| Key | Action | Allowed when |
|---|---|---|
| `h` | Go to the notifications screen | Always |
| `n` | Open My Notifications on the web (`https://home.atlassian.com/notifications`) | Logged in |
| `u` | Toggle unread only | Logged in and not in the initial load |
| `p` | Toggle group by product | Logged in |
| `t` | Toggle group by title | Logged in |
| `f` | Open/close the filter screen | Logged in |
| `r` | Refresh (switching to the notifications screen first if elsewhere) | Not in the initial load |
| `s` | Open/close the settings screen | Logged in |
| `a` | Open the accounts screen | Logged in and on the settings screen |
| `q` | Quit the app | Logged out or on the settings screen |
| `↑` `↓` | Move between notifications (with no focus, `↓` goes to the first item and `↑` to the last) | Notifications screen |
| `Shift+↑` / `Shift+↓` | First / last notification | Notifications screen |
| `Enter` | Open the focused notification | Notifications screen |
| `a` | Toggle the read state of the focused notification | Notifications screen |

`a` opens the accounts screen on the settings screen and toggles read state on the notifications screen (different screens, so they do not overlap). When the window loses focus, the notification focus is cleared.

Global shortcut: `Cmd+Shift+G` opens/closes the window. It can only be turned on or off in settings (the key cannot be changed). On by default.

### 2.15 Settings and defaults (`stores/defaults.ts`, `stores/types.ts`)

| Group | Key | Default | Meaning |
|---|---|---|---|
| Appearance | `language` | en | en, de, es, fr |
| | `theme` | LIGHT | SYSTEM, LIGHT, DARK |
| | `zoomPercentage` | 100 | Zoom level |
| | `showAccountHeader` | true | Show the account header |
| Notifications | `markAsReadOnOpen` | true | Mark as read when opened |
| | `delayNotificationState` | false | Keep read notifications in the list until the next fetch |
| | `fetchOnlyUnreadNotifications` | true | Fetch unread only |
| | `groupNotificationsByProduct` | false | Group by product |
| | `groupNotificationsByProductAlphabetically` | false | Sort product groups alphabetically |
| | `groupNotificationsByTitle` | true | Group by title (server) |
| Tray | `showNotificationsCountInTray` | true | Show the count in the menu bar |
| | `useUnreadActiveIcon` | true | Highlighted icon when there are unread notifications |
| | `useAlternateIdleIcon` | false | Light idle icon for dark menu bars |
| System | `openLinks` | FOREGROUND | Open links in the foreground / background |
| | `keyboardShortcutEnabled` | true | Global shortcut |
| | `showSystemNotifications` | true | System notifications |
| | `playSoundNewNotifications` | true | Sound for new notifications |
| | `notificationVolume` | 20 | Sound volume |
| | `enableAnonymousAnalytics` | true | Anonymous analytics (the default in code. The FAQ says "off by default", so they disagree) |
| | `keepWindowOnBlur` | false | Keep the window open when it loses focus |
| | `useX11Backend` | false | Linux only |
| | `openAtStartup` | true | Launch at login |

Filter state (`engagementStates`, `categories`, `readStates`, `products`, `actors`) is stored separately from settings, and every default is an empty array. The settings screen has "Reset settings".

### 2.16 Accounts (`stores/useAccountsStore.ts`, `routes/Login.tsx`)

- Account fields: `id` (Atlassian accountId), `username` (e-mail), `token` (stored encrypted), `name`, `avatar`, `hostnameHints: [{hostname, cloudId?}]`
- Login: enter username + token → `Me` succeeds → account added. The same username (trimmed, case-insensitive) cannot be added twice
- **Changed after Phase 0 (G3 failed):** login also requires the site host name. It is normalized like a hint (a pasted URL keeps only its host), resolved with `RetrieveCloudIDsForHostnames` and stored as the account's first hint. A host name that does not resolve fails the login
- Adding a host name hint: trim and lowercase → reject duplicates → reject if `RetrieveCloudIDsForHostnames` does not return a cloudId ("Could not resolve this host name to a site")
- Account refresh (hourly and on wake): `Me` + cloudIds again if there are hints
- Accounts screen: per account, open the profile (`https://home.atlassian.com/people/{accountId}`), refresh, log out, manage host names, add a new account
- Account header: avatar and name (click opens the profile), count (`999+` above 999), My pull requests (`https://bitbucket.org`), mark the whole account as read (confirmation dialog), collapse/expand
- Product header: product name and count (click opens the product home URL if there is one), mark the whole product as read, collapse/expand
- Token creation page: `https://id.atlassian.com/manage-profile/security/api-tokens`
- Token help page: `https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/#Create-an-API-token-with-scopes`

---

## 3. Feature parity and intentional differences

### 3.1 Ported as is

All of 2.1 to 2.14 and 2.16 in section 2. See section 9 for phase assignment.

### 3.2 Intentional differences

| Atlassify | Native app | Reason |
|---|---|---|
| Treats everything from the first fetch after launch as new and shows system notifications and plays a sound | The first successful fetch per account is stored as a baseline only, with no notification | Removes the "You have N notifications" that appears on every launch |
| `theme` defaults to LIGHT | Defaults to SYSTEM | macOS convention |
| `useAlternateIdleIcon` setting | Removed | Template images adapt to the menu bar brightness automatically |
| `zoomPercentage`, `language`, `useX11Backend`, `enableAnonymousAnalytics` | Removed | Zoom is a web view feature. Language follows the macOS per-app language setting (English and Korean provided). X11 is Linux only. No analytics |
| `openAtStartup` defaults to true (registered without asking the user) | Defaults to false, turned on in settings | Do not register a login item without asking |
| When a token expires, remove the account and add it again | "Replace token" on the account management screen | API tokens live at most 365 days, so this happens regularly |
| If the group ID lookup fails, only log it and call the mutation with the remaining IDs (even with 0 IDs) | A failed group ID lookup is a failure of that notification, and the mutation is not called with 0 IDs | Prevents a state where the view shows read but the server has not changed |
| Login validation only checks HTTP success | Success requires `data.me.user.accountId` | Filters out 200 responses that carry only `errors` |
| HTTP 401, 404 → BAD_CREDENTIALS | 401, 403, 404 → BAD_CREDENTIALS | Missing permissions also require the user to fix the token |
| On any failure, retry once after 30 seconds | Retry once after 30 seconds only for network errors. HTTP 429 waits until `Retry-After`, 5xx waits for the next poll | The Atlassian GraphQL documentation says "do not retry 5xx" and "follow the RETRY-AFTER header for 429" |
| Atlassian product logos (`@atlaskit/logo`) | SF Symbols + product name text | No Atlassian trademark images in a personal repository |
| Automatic updates (electron-updater) | None until Phase 3. See 8.10 | Update files cannot be downloaded without authentication from a private repository |
| Settings, filters and accounts are screen switches inside the window | Same (switches inside the popover) | In a menu bar-only app (no Dock icon), a separate settings window makes activation and focus handling tricky |

---

## 4. Risks

| ID | Risk | Evidence | Response |
|---|---|---|---|
| R1 | The `notifications` GraphQL API is in the public schema but is not guaranteed for external clients. There is precedent for behavior changing silently while responses stay 200 | Atlassify issue #3207: since 2026-06-15, fetching without `collabContextRoutingAri` returns only old notifications on some tenants (Atlassian never confirmed the cause; this is the reporters' guess). Source comments: `hasNextPage` is always true, short pages, and `bodyItems` must be in the query or Confluence "shared a page with you" notifications go missing | Isolate the API layer in a single `AtlassianAPI` module. Query strings in one file. Decoding treats everything except the 8 non-null fields as optional. Keep using `scripts/api-spike.sh` as a pre-release check script. Watch Atlassify repository releases and follow API-related fixes |
| R2 | API token (Basic) is the only authentication method | Atlassify issues #129 (Atlassian SSO, blocked), #1077 (OAuth not properly supported for notifications) — maintainer notes, not verified by me | PRE-1. Accept that there is no alternative and proceed. If it breaks, revisit the design |
| R3 | Whether the claim "notifications-related GraphQL stops accepting API tokens after 2026-10-31" is true | **Unverified.** Both searches on community.atlassian.com were blocked with HTTP 429, so the original post was not read. What was checked: (1) the first page of the developer.atlassian.com changelog and search results for "API token" and "without scopes" have no such announcement. (2) Atlassify still uses Basic auth against the same endpoint in its latest commit on 2026-12-06, shipped releases on 2026-11-04 and 11-10, and no authentication failure issues from October to December turn up in search. (3) Developer community topic 92510 (2025-05 to 07) gives no end date for unscoped tokens | Today (2026-12-09) is already past that date. If G1 in Phase 0 passes, the claim is confirmed false at least for the user's tenant and token. If the Electron app in use is still receiving new notifications, that is the same evidence. **Result (2026-12-09): G1 passed** |
| R4 | Unclear whether `notifications` works with scoped API tokens | The Atlassify FAQ (updated 2026-08-15) recommends scoped tokens with `read:account`, `read:jira-work`. Issue #2837 (2026-07-31, open, blocked) says "the notifications query does not support the scopes in the scoped token wizard". The two records disagree. Atlassian documentation says scoped tokens target REST through `api.atlassian.com` and does not mention GraphQL | Test both token kinds in G2 of Phase 0 and decide the login screen guidance from the result |
| R5 | API token lifetime and revocation policy | Atlassian documentation: expiry 1 to 365 days. Changelog 2026-12-04: from 2027-03-01, personal API tokens unused for 90 days are revoked automatically | An app that polls every minute is not affected by "unused revocation". Expiry is handled by "Replace token" on the BAD_CREDENTIALS screen |
| R6 | Rate limits | Atlassian GraphQL documentation: per-user, cost-based, 10,000 points per minute by default. Exceeding it gives HTTP 429 + `RETRY-AFTER` (the example is a timestamp like `2021-05-10T11:00Z`, not seconds). Per-query cost is **unverified** | Normal volume is about one call per account per minute (multiplied by the number of pages above 100 notifications and by the number of host name hints). Running alongside the Electron app during the transition shares the same user limit. `Retry-After` is parsed in both seconds and timestamp forms |
| R7 | On some tenants, fetching without `collabContextRoutingAri` returns an old list | Same issue as R1. There is no known criterion for which tenants are affected | G3 in Phase 0 compares the latest notification time with the web view. If affected, pull the host name hint feature into Phase 1 (P1-14). **Result (2026-12-09): affected.** Unscoped calls returned nothing; the site host name is now required at sign-in and every call is routed |
| R8 | The engagement filter and some product inference depend on English messages | 2.8 | Check messages per account language in Phase 0. If non-English messages arrive, add a Phase 2 task to research whether `content.type` or `analyticsAttributes` can be used instead (prerequisite of P2-2). **Result (2026-12-09): non-English messages confirmed.** Structured engagement rules added (`EngagementInference`); the rest is listed as a known limitation in `docs/api-spike-result.md` |
| R9 | Without a signing certificate, distributed files are blocked by Gatekeeper | PRE-3 | 9.3 |
| R10 | During development, ad-hoc signing changes the signature identity on every build, so the Keychain access prompt appears every time | macOS Keychain access control is tied to the code signature | If the `CODESIGN_IDENTITY` environment variable is set, sign with that certificate (P1-12). Create a self-signed development certificate once and reuse it |
| R11 | An app without a Dock icon is subject to App Nap, so timers may be delayed | macOS behavior. How much it delays this app is **unverified** | In P2-13, measure for 1 hour and decide whether to apply `ProcessInfo.beginActivity` based on the threshold (interval above 120 seconds) |
| R12 | No Xcode | Section 0 | Absorbed by the decision in 8.2. See 9.3 for multi-architecture builds |
| R13 | Missing fork-only features | No fork source | Out-of-scope item in section 1. Needs user confirmation |
| R14 | Name and trademarks | No Atlassian trademark in the app name. Trademark and existing-app conflicts of candidate names are **unverified** | Section 7. "Unofficial app, not affiliated with Atlassian" statement in the README |

---

## 5. Alternatives and decisions

### 5.1 Minimum macOS version → **macOS 14 (Sonoma)**

Where the decision splits:

- macOS 13: the minimum for `SMAppService` and `MenuBarExtra`. But there is no `@Observable` (Observation) and no `onKeyPress` → state management would have to use `ObservableObject`, and all key input would have to be written in AppKit
- macOS 14: `@Observable`, `onKeyPress`, `ContentUnavailableView`, `SettingsLink` are available. Same as the repository precedent. Builds with the current Command Line Tools SDK (15.2) (verified)
- macOS 15 and later: no API this app really needs. macOS 26-only design APIs are not in the current SDK (15.2)

Revisit when: every colleague who will use it is confirmed to be on macOS 15 or later and an API exclusive to 15+ becomes necessary. The distribution of colleagues' macOS versions is **unverified**.

### 5.2 Menu bar implementation → **`NSStatusItem` + `NSPopover` (SwiftUI content)**

`MenuBarExtra(.window)` needs less code (about 50 lines less). But three things needed for Atlassify parity cannot be done with public API.

| Required behavior | `MenuBarExtra` | `NSStatusItem` + `NSPopover` |
|---|---|---|
| Open/close the window with the global shortcut (`Cmd+Shift+G`) | No API to open/close the window from code (as of the macOS 15 SDK. Whether later versions added one is **unverified**) | `popover.show` / `performClose` |
| Right-click menu on the status icon | Not possible | Distinguish with `button.sendAction(on: [.leftMouseUp, .rightMouseUp])` |
| Keep the window open after losing focus (`keepWindowOnBlur`) | Not possible | Switch `popover.behavior` between `.transient` and `.applicationDefined` |
| Open/close callbacks (fetch on open, reset focus on close, release the view while closed) | None | `NSPopoverDelegate` |

If those three features were out of scope, `MenuBarExtra` would be better. They are in Phase 2, so to avoid rewriting midway, start with `NSStatusItem`.

Revisit when: focus or key input problems with `NSPopover` reproduce in the Phase 1 check (P1-13) → switch to a borderless `NSPanel` (`.nonactivatingPanel`). Designed so that only the `PopoverController` file changes (8.3).

### 5.3 SwiftPM vs Xcode project → **One SwiftPM package + a bundle assembly script**

The decision is whether to do by script what Xcode does for you.

| Item | SwiftPM + script | Xcode project (including XcodeGen) |
|---|---|---|
| Builds on this Mac now | Yes (verified) | Needs Xcode installed |
| `.app` bundle, `Info.plist`, entitlements | Assembled by `scripts/bundle.sh` | Automatic |
| App icon, images | Generate `.icns` with `iconutil`, use SF Symbols. No asset catalog | Asset catalog |
| Signing and notarization | Call `codesign` and `notarytool` directly (both present) | `xcodebuild archive` |
| Embedded frameworks such as Sparkle | Framework copy, rpath and nested signing by hand (a lot of work) | Automatic |
| Implementation done by a CLI agent | All plain text files | `.pbxproj` is hard to edit by hand. Possible with XcodeGen |
| Repository precedent | Same as the author's other SwiftPM app | None (would be the first in this user's repositories) |

Choose SwiftPM. Accepted inconveniences: no asset catalog, maintaining the bundle script, extra work if Sparkle is adopted.

Revisit when: the decision to adopt Sparkle is made (8.10), or the bundle script breaks on signing problems twice or more → move only the executable target to an Xcode app target (XcodeGen `project.yml`). All logic and views live in library targets, so only `Sources/Atlarm/` and `Support/` move.

Rules for building an app bundle with SwiftPM:
- Do not declare `resources:` on library or executable targets. If declared, SwiftPM creates `<package>_<target>.bundle` and `Bundle.module` looks for it at `Bundle.main.bundleURL`, that is, the top level of the `.app` (as of Swift 6.0), and putting files at the top level breaks code signing. Keep resources in `Support/Resources/`, have the script copy them to `Contents/Resources/`, and read them with `Bundle.main` in code. Test target fixtures may use `resources:`
- Do not name the entry point file `main.swift`; use `@main`

### 5.4 Test framework → **Swift Testing**

Command Line Tools have no XCTest, only Swift Testing (verified). It also works as is in environments with Xcode.

### 5.5 Third-party dependencies → **Zero in Phases 0 to 2**

The global shortcut wraps Carbon `RegisterEventHotKey` directly (about 60 lines, no Accessibility permission needed). Atlassify cannot change the key either, so a library with a recording UI is unnecessary. Revisit when: a key change feature is added → consider the `KeyboardShortcuts` package.

---

## 6. Architecture

### 6.1 Modules

```
Package.swift                      swift-tools-version: 6.0, platforms: [.macOS(.v14)]
Sources/
  AtlassianAPI/                    Depends on Foundation only. Network and DTOs
  NotifierCore/                    Depends on AtlassianAPI. Domain, state, policies. Must not import AppKit or SwiftUI
  NotifierPlatform/                Depends on NotifierCore. Security, UserNotifications, ServiceManagement, Carbon, Network, AppKit
  NotifierUI/                      Depends on NotifierCore. SwiftUI screens
  Atlarm/                          Executable target. Only assembles the four above (entry point, AppDelegate)
Tests/
  AtlassianAPITests/               URLProtocol stub, JSON fixtures
  NotifierCoreTests/
Support/
  Info.plist  Atlarm.entitlements  AppIcon.icns  Resources/(en.lproj, ko.lproj)
scripts/
  api-spike.sh  bundle.sh  run-dev.sh  release.sh  install.sh
docs/
  api-spike-result.md  INSTALL.md
```

Library target names do not include the app name. If the app is renamed, only the `Sources/Atlarm/` directory name, the executable target name in `Package.swift`, `Support/Info.plist`, `Support/*.entitlements` and the `APP_NAME` variable in `scripts/*.sh` change.

Dependency direction: `Atlarm` → `NotifierUI`, `NotifierPlatform` → `NotifierCore` → `AtlassianAPI`. `NotifierUI` and `NotifierPlatform` do not depend on each other.

### 6.2 Type placement

**AtlassianAPI**

| File | Contents |
|---|---|
| `GraphQLDocuments.swift` | `enum GraphQLDocuments` with the 6 string constants from Appendix A.1 to A.3: `me`, `myNotifications`, `notificationsByGroupId`, `markAsRead`, `markAsUnread`, `cloudIDsForHostnames` |
| `Credentials.swift` | `struct Credentials: Sendable { username: String; token: String }`, `var basicAuthorizationHeader: String` |
| `Endpoints.swift` | `graphQL = URL("https://home.atlassian.com/gateway/api/graphql")`, `jiraProject(cloudID:projectKey:)` |
| `Responses.swift` | `Decodable` DTOs. Nullability exactly as in Appendix A.5. `bodyItems` stays in the query but is not declared in the DTO (skipping decoding saves memory) |
| `APIError.swift` | `enum APIError: Error, Equatable { unauthorized(status: Int), rateLimited(retryAt: Date?), server(status: Int), graphQL(messages: [String]), transport(URLError.Code), decoding(String) }` |
| `RetryAfter.swift` | `static func parse(_ header: String?, now: Date) -> Date?` — three formats: integer seconds, ISO 8601 timestamp (including the `2021-05-10T11:00Z` form), HTTP-date |
| `AtlassianClient.swift` | The protocol below and its `URLSession` implementation |

```swift
public protocol AtlassianClientProtocol: Sendable {
    func me(_ c: Credentials) async throws -> MeUser
    func myNotifications(_ c: Credentials, after: String?, flat: Bool,
                         readState: ReadState?, cloudID: String?) async throws -> NotificationFeedPage
    func notificationIDs(_ c: Credentials, groupID: String, groupSize: Int,
                         readState: ReadState?, cloudID: String?) async throws -> [String]
    func markAsRead(_ c: Credentials, ids: [String], cloudID: String?) async throws
    func markAsUnread(_ c: Credentials, ids: [String], cloudID: String?) async throws
    func cloudIDs(_ c: Credentials, hostnames: [String]) async throws -> [String: String] // lowercased hostname → cloudId
    func jiraProjectType(_ c: Credentials, cloudID: String, projectKey: String) async throws -> String
}
```

- `URLSession` configuration: `URLSessionConfiguration.ephemeral`, `timeoutIntervalForRequest = 30`, `httpCookieStorage = nil`, `urlCache = nil`, `waitsForConnectivity = false`
- HTTP status handling: 200 to 299 → decode, then `.graphQL` if `errors` is not empty. 401, 403, 404 → `.unauthorized`. 429 → `.rateLimited(RetryAfter.parse(...))`. 500 and above → `.server`. Other 4xx → `.server(status)`
- `collabContextRoutingAri`: if `cloudID` is nil, the key is not put in variables
- The token and the `Authorization` header never appear in any log

**NotifierCore**

| Area | Types |
|---|---|
| Models | `Account { id: String(accountId), username, name, avatarURL: URL?, hostnameHints: [HostnameHint] }`, `HostnameHint { hostname, cloudID: String? }`, `AppNotification` (2.5), `Product` (11-case enum + `displayName`, `homeURL`), `ReadState`, `Category`, `Engagement`, `ActorKind`, `AccountFeed { account, notifications, hasMore, error: FeedError? }`, `FeedError { badCredentials, badRequest, network, offline, rateLimited(until: Date?), unknown }` |
| Transform | `NotificationTransformer` (2.5), `ProductInference` (2.6, the Jira lookup is injected through the `JiraProjectTypeResolving` protocol), `ProductDisplayRules` (2.7), `NotificationLinkResolver` (URL rule from 2.5 + https only, host required, no userinfo) |
| Fetch | `FeedPaginator` (the 5 stop conditions in 2.4), `AccountFeedFetcher` (parallel per-scope fetch and merge) |
| Filter and group | `FilterState`, `NotificationFilter` (2.8), `ProductGrouping`, `OrderStabilizer` (2.9) |
| State | `@MainActor @Observable` classes: `AccountStore`, `SettingsStore`, `FilterStore`, `NotificationStore`, `NavigationModel` (current `Route`, focused notification id) |
| Policy | `NewNotificationDetector` (2.11 + the baseline rule in 3.2), `StatusSnapshot { count, hasMore, hasAnyError, isOnline }` and `StatusPresentation` (title and icon decision in 2.12), `ShortcutRouter` (the 2.14 table as a pure function: `(key, modifiers, context) -> ShortcutAction?`), `PollingScheduler` |
| Ports to the outside | `TokenStore`, `NotificationPresenting`, `LinkOpening`, `SoundPlaying`, `LoginItemControlling`, `KeyValueStoring` (UserDefaults abstraction) |

**NotifierPlatform**: `KeychainTokenStore`, `UserNotificationPresenter`, `WorkspaceLinkOpener`, `SystemSoundPlayer`, `LoginItemController`, `GlobalHotKey`, `NetworkMonitor` (`NWPathMonitor`), `WakeObserver`, `StatusItemController`, `PopoverController`, `MainWindowController`, `MainMenu`, `KeyEventMonitor`

**NotifierUI**: `RootView` (Route switching), `LoginView`, `NotificationListView`, `AccountSectionView`, `ProductSectionView`, `NotificationRowView`, `FiltersView`, `SettingsView`, `AccountsView`, `ManageAccountView`, `ToolbarView` (bottom toolbar), `StateViews` (all read / error / loading)

**Atlarm (executable target)**: `AtlarmMain.swift` (`@main`, `NSApplication.shared.setActivationPolicy(.accessory)`, `run()`), `AppDelegate.swift` (object creation and wiring)

### 6.3 State flow

```
PollingScheduler ──(60 s / wake / network restored / popover opened / manual)──▶ NotificationStore.refresh()
NotificationStore.refresh()
  ├─ per account in parallel: token from TokenStore → AccountFeedFetcher → NotificationTransformer → AccountFeed
  ├─ assign order with OrderStabilizer
  ├─ NewNotificationDetector → (apply filters) → NotificationPresenting, SoundPlaying
  └─ update feeds → SwiftUI views, StatusItemController (observes StatusSnapshot)
```

- `NotificationStore.feeds` is unfiltered data. The view uses `visibleFeeds`, a computed property that applies `FilterStore`
- Only one fetch runs at a time. A fetch request that arrives while fetching is ignored
- Races between read actions and fetches: `NotificationStore` keeps a `generation: Int`. Starting a read action increments it. A fetch remembers the `generation` at its start and discards its result if the value differs when it finishes (same effect as Atlassify's "cancel the fetch in progress")
- `StatusItemController` reads `store.statusSnapshot` inside `withObservationTracking`, and on a change notification redraws on the main actor and registers again
- Even in Phase 1, which uses a single account, `AccountStore.accounts` and `NotificationStore.feeds` are arrays from the start, so the storage format does not change in Phase 2

### 6.4 Storage

| Data | Location | Format |
|---|---|---|
| API token | Keychain (login keychain, generic password) | `kSecClass = kSecClassGenericPassword`, `kSecAttrService = <bundle id>`, `kSecAttrAccount = lowercased username` |
| Account list (without tokens) | `UserDefaults` key `accounts.v1` | JSON |
| Settings | `UserDefaults` key `settings.v1` | JSON |
| Filters | `UserDefaults` key `filters.v1` | JSON |
| Notification list | Not stored | Fetched at launch |

- `kSecUseDataProtectionKeychain` is not used. It requires the `keychain-access-groups` entitlement (which needs a provisioning profile), so it does not work in ad-hoc signed builds
- `kSecAttrAccessible` is not set. That attribute only means something for data protection keychain items. The login keychain stays unlocked after login, so polling can read the token while the screen is locked. If the user turned on "Lock on sleep" in Keychain Access, reading fails, and that account is shown as BAD_CREDENTIALS as described in 8.4
- Removing an account also removes its Keychain item. "Reset app" removes the three `UserDefaults` keys and every Keychain item of this service
- Tokens from the Electron app cannot be migrated (they are encrypted for that app only with Electron `safeStorage`). The user enters the token again

---

## 7. Name

Settled on **Atlarm** (atla + alarm) (2026-12-09). Repository `ones1kk/atlarm`, bundle id `io.github.ones1kk.atlarm`, executable target `Atlarm`.

Checked (2026-12-09): 0 results in GitHub repository search, no npm `atlarm`, no Homebrew cask `atlarm`, no app with the same name on the web or the Mac App Store. USPTO and EUIPO trademark searches were not done (**unverified**).

Atlassian trademark rules: use the names Atlassian, Jira and Confluence only to describe compatibility, as in "for Jira", and use Atlassian logos and icons nowhere. No clause directly forbidding the `Atla` prefix was found, but the similar sound leaves some chance of an objection.

Put a non-affiliation disclaimer in the README and the About screen (see README). Queries and rules were ported from Atlassify, so `THIRD_PARTY_NOTICES.md` includes the full Atlassify MIT license text and copyright notice (`Copyright (c) 2024-2025 Adam Setch`).

---

## 8. Design by area

### 8.1 Entry point and app shape

- `Info.plist`: `LSUIElement = true` (no Dock icon), `CFBundleIdentifier`, `CFBundleShortVersionString`, `CFBundleVersion`, `LSMinimumSystemVersion = 14.0`, `NSHumanReadableCopyright`
- Use an AppKit entry point instead of the SwiftUI `App` lifecycle, because there is no `Scene` to show. Views are hosted in `NSHostingController`
- Main window (`MainWindowController`): the same `RootView` in a regular window with its own `NavigationModel`. It opens at launch when no account is signed in (`MainWindowPolicy`), and whenever the app is opened again while running (`applicationShouldHandleReopen`, e.g. from Finder, Launchpad or Spotlight). The menu bar item can be hidden by a crowded menu bar, the notch or the macOS menu bar settings, so the app must not be reachable only through it. The app stays `.accessory`: `NSApp.activate(ignoringOtherApps: true)` + `makeKeyAndOrderFront` brings the window to the front at launch and on reopen. Closing the window keeps the app running
- Main menu (`MainMenu`): never shown in an accessory app, but AppKit sends Cmd+X/C/V/A/Z, Cmd+W and Cmd+Q through its key equivalents. Without it, pasting into text fields does not work
- Running without a bundle (`swift run Atlarm`) must not crash: if `Bundle.main.bundleIdentifier == nil`, `UserNotificationPresenter` and `LoginItemController` are swapped for implementations that do nothing (`UNUserNotificationCenter.current()` terminates the process with an exception when called without a bundle)

### 8.2 Status icon (`StatusItemController`)

- `NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)`, `autosaveName = "AtlarmStatusItem"`, then `isVisible = true`
- Icons (SF Symbols): idle `bell` (template), active `bell.badge.fill` (palette rendering, `controlAccentColor` on the badge), offline `bell.slash` (template), error `exclamationmark.triangle` (template). If `useUnreadActiveIcon` is off, idle instead of active
- Title: `StatusPresentation.title(snapshot, settings)` (2.12)
- Left click: open/close the popover. Right click or Control-click: menu — Show/Hide, Refresh, Open My Notifications, Reset…, About, Quit (`Cmd+Q`)
- Accessibility: `button.setAccessibilityLabel("{app name}, {N} unread notifications")`

### 8.3 Popover (`PopoverController`)

- `NSPopover`, `contentSize = 420 × 560`, `animates = true`
- `behavior`: `.transient` if `keepWindowOnBlur` is false, `.applicationDefined` if true
- On open: `NSApp.activate(ignoringOtherApps: true)` → `popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)` → `popover.contentViewController?.view.window?.makeKey()`
- `NSPopoverDelegate`: in `popoverDidShow`, start `KeyEventMonitor` + `refresh()` if the last successful fetch is older than 60 seconds. In `popoverDidClose`, stop `KeyEventMonitor` + clear the focused notification id + return to the notifications screen
- `NSHostingController` is created on first open and kept. If the P2-14 memory measurement exceeds the target (60 MB), change it to release 60 seconds after closing
- The public interface is only four members: `toggle()`, `show()`, `close()`, `isShown`. Switching to `NSPanel` changes only this file

### 8.4 Keychain (`KeychainTokenStore`)

```swift
public protocol TokenStore: Sendable {
    func token(for username: String) throws -> String?
    func setToken(_ token: String, for username: String) throws   // SecItemUpdate if it exists, otherwise SecItemAdd
    func deleteToken(for username: String) throws
    func deleteAll() throws
}
```

- Errors are thrown as `KeychainError(status: OSStatus)`. `errSecItemNotFound` returns `nil`
- Keychain errors during a fetch (`errSecAuthFailed`, `errSecInteractionNotAllowed`, etc.) are treated as `FeedError.badCredentials` for that account (the same as Atlassify treating `safeStorage` errors as BAD_CREDENTIALS)
- Tests use `InMemoryTokenStore`. `KeychainTokenStore` itself is not tested automatically; it is checked manually in P1-13

### 8.5 Multiple accounts

- Each account is fetched independently and failures are isolated. If one account fails, the others' results are still shown
- A global error is shown only when every account has the same error (2.13)
- Read actions are called per account. "Mark the whole account as read" and "mark the whole product as read" target only that account's (or that account's product's) notifications
- Account identity: storage and Keychain keys use the lowercased username; API and link identifiers use the `accountId` returned by `Me`

### 8.6 Polling and background behavior (`PollingScheduler`)

```swift
// pseudo code
while !Task.isCancelled {
    await store.refresh()
    try await sleep(.seconds(60), tolerance: .seconds(5))   // ContinuousClock
}
```

- Use `ContinuousClock`. Time spent asleep counts as elapsed, so the next fetch starts right after wake
- Give a `tolerance` so the system can coalesce timer wake-ups
- `sleep` is an injectable closure (a fake clock in tests)
- Immediate fetch triggers: `NSWorkspace.didWakeNotification`, `NSWorkspace.sessionDidBecomeActiveNotification`, screen unlock (`com.apple.screenIsUnlocked` on `DistributedNotificationCenter`), `NWPathMonitor` changing from unsatisfied to satisfied, popover opened (after 60 seconds), manual refresh, changes to accounts, `fetchOnlyUnreadNotifications` or `groupNotificationsByTitle`
- When offline, skip the fetch and set `isOnline = false`
- Retry (3.2): network error → once after 30 seconds. `rateLimited(retryAt)` → skip that account until `retryAt` (60 seconds if `retryAt` is nil). 5xx waits for the next cycle
- Account profile refresh runs in a separate loop every hour and on wake
- App Nap: measured and decided in P2-13 (R11)

### 8.7 System notifications (`UserNotificationPresenter`)

- When to ask for permission: `requestAuthorization(options: [.alert])` right after the first successful account login. Not asked at app launch
- Content as described in 2.11. `content.sound = nil` (the app plays the sound), `content.userInfo = ["url": <string>]` (only for a single notification), `content.threadIdentifier = <accountId>`
- Identifier: the notification id for one notification, `"batch-" + UUID` for several
- Click handling (`UNUserNotificationCenterDelegate.didReceive`): if there is a `url`, close the popover and call `LinkOpening.open(url, activate: true)`; otherwise open the popover
- Return `[.banner, .list]` from `willPresent` so notifications show even when the app is in front
- If permission is denied, show "Allow it in macOS notification settings" and a button to open System Settings below the "System notifications" item on the settings screen
- Sound (`SystemSoundPlayer`): `NSSound(named: "Glass")`, `volume = notificationVolume / 100`. Verified that `/System/Library/Sounds/Glass.aiff` exists on this Mac

### 8.8 Launch at login (`LoginItemController`)

- `SMAppService.mainApp.register()` / `unregister()`
- Each time the settings screen appears, read `SMAppService.mainApp.status` and reflect it in the toggle (the user can turn it off directly in System Settings). If `.requiresApproval`, show "Allow it in System Settings > General > Login Items"
- `status` is the source of truth, not the stored setting value
- When running outside `/Applications`, show "Move the app to the Applications folder before turning this on" below the toggle (registration breaks when the path changes)

### 8.9 Global shortcut (`GlobalHotKey`)

- Carbon `RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(cmdKey | shiftKey), ...)` + `InstallEventHandler` (`kEventClassKeyboard`, `kEventHotKeyPressed`)
- The callback hops to the main actor and calls `PopoverController.toggle()`
- Register/unregister when `keyboardShortcutEnabled` changes. On registration failure (`OSStatus != noErr`, e.g. another app already uses it), show "Another app is using this shortcut" on the settings screen

### 8.10 Automatic updates → **Deferred**

- While the repository is private, Sparkle's appcast and update files cannot be downloaded without authentication. Setting up separate public hosting does not fit the "no company-specific configuration" condition or the cost
- Until Phase 3: new versions go to GitHub Releases, and users download and replace the app themselves. The app's About shows the current version
- Revisit when: (1) the repository is made public, or (2) there are more than 5 users and 2 or more releases a month → adopt Sparkle 2 (EdDSA-signed appcast, published on GitHub Pages or Releases). Look at the revisit condition in 5.3 (moving to an Xcode app target) at the same time

### 8.11 Signing and distribution strategy

Common: Hardened Runtime on (`codesign --options runtime`). Entitlements are empty (`allow-jit`, `allow-unsigned-executable-memory` and `disable-library-validation`, needed by the Electron app, are all unnecessary). App Sandbox is not enabled (not required for Developer ID distribution. Revisit when: distributing on the Mac App Store is decided).

| | Option A: Developer ID + notarization (recommended) | Option B: install from source |
|---|---|---|
| Prerequisite | Apple Developer Program membership (PRE-3). With an individual membership, the signer is shown as a personal name | None |
| What the recipient does | Unzip, move to `/Applications` and run | Install Command Line Tools (`xcode-select --install`), repository access, `git clone`, then `./scripts/install.sh` |
| Gatekeeper | Passes | Files built on your own Mac get no quarantine attribute, so they are not blocked |
| Keychain prompt | Does not appear across versions (same signer) | Appears once per update (ad-hoc signing) |
| Colleagues who are not developers | Possible | Hard |

Where the decision splits: whether any recipient will not install developer tools. If so, option A is the only way. Simply handing out an unsigned zip is not used (every recipient would have to click "Open Anyway" in System Settings or remove the quarantine attribute in Terminal).

While the repository is private, Release files can be downloaded in a browser only by repository collaborators. Add colleagues as collaborators, or send the notarized zip over a messenger.

Architecture: build arm64 only by default. If any colleague uses an Intel Mac (**unverified**), build separately with `swift build -c release --triple x86_64-apple-macosx14.0` and combine with `lipo -create`. The `swift build --arch arm64 --arch x86_64` approach is believed to need Xcode, but this is **unverified**.

### 8.12 Test strategy

**API layer (`AtlassianAPITests`)** — `URLProtocol` stub

- Create `AtlassianClient` with a session whose `URLSessionConfiguration.ephemeral.protocolClasses` contains `StubURLProtocol`
- Swift Testing runs tests in parallel. With the stub handler in a single static variable, tests overwrite each other. Put `configuration.httpAdditionalHeaders = ["X-Stub-ID": UUID]` on each session, and have the stub look up the handler by that ID in a lock-protected `[String: Handler]`
- Inside `URLProtocol`, the POST body arrives as `request.httpBodyStream`, not `request.httpBody`. Keep a `bodyData()` helper in the test target that reads the stream to the end into `Data`
- What to check:
  - Request: URL, method, the 4 headers (2.1), the body's `query` equals the `GraphQLDocuments` constant, `variables` (no `collabContextRoutingAri` key when cloudID is nil, `ari:cloud:platform::site/{id}` when present, JSON null when `readState` is nil)
  - Response: fixture decoding (including null fields), 200 with only `errors`, 401/403/404, 429 + `Retry-After` in three formats, 500, broken JSON, `URLError(.notConnectedToInternet)`
- Fixtures are real responses captured in Phase 0, **anonymized**, under `Tests/AtlassianAPITests/Fixtures/` (P0-6)

**Domain (`NotifierCoreTests`)** — a fake `AtlassianClientProtocol` implementation (`FakeAtlassianClient`: records calls + returns preloaded responses)

- `FeedPaginator`: each of the 5 stop conditions, a next page after a 99-item page, stop on an empty page even if `hasNextPage` is true, `hasMore` when reaching 999
- `AccountFeedFetcher`: 0 hints (one unscoped fetch), 2 hints (parallel, deduplicated, sorted by time)
- `ProductInference`: every row of the 2.6 table as a parameterized test
- `ProductDisplayRules`: every exception in the 2.7 table
- `NotificationFilter`: OR within a group, AND between groups, empty groups ignored, the 3 engagement decisions and null
- `OrderStabilizer`, `ProductGrouping` (first-appearance order, alphabetical)
- `NotificationStore`: optimistic read updates (removed and kept cases), split by cloudId, group ID lookup, only the failed batch restored on partial failure, fetch results finishing during a read action are discarded
- `NewNotificationDetector`: no notification on the first fetch, only new ids from the second fetch on, filtered ones excluded
- `StatusPresentation`: every combination in 2.12
- `ShortcutRouter`: every row and allowed condition of the 2.14 table
- `PollingScheduler`: interval, one retry on network error, 429 wait, with a fake `sleep`
- `SettingsStore`, `FilterStore`, `AccountStore`: save/restore, restoring JSON with unknown keys (compatibility with older versions)

**Not automated**: SwiftUI views and all of `NotifierPlatform`. Checked with per-phase manual checklists (P1-13, P2-14). Revisit when: UI regressions happen twice → consider snapshot tests.

**Real API check**: run `scripts/api-spike.sh` manually before each release (R1).

---

## 9. Tasks by phase

The "done when" condition of each task must be met before moving to the next task. Commit and push only when the user says so.

### Phase 0 — API check

| ID | Task | Output | Done when |
|---|---|---|---|
| P0-1 | (User) Settle the name (PRE-2), create a private repository on GitHub, clone it locally. Check that this repository's `git config user.email` is not a company address | Empty repository | Clone done |
| P0-2 | Write `scripts/api-spike.sh` following the "Script specification" below | `scripts/api-spike.sh`, `spike-output/` in `.gitignore` | `bash -n scripts/api-spike.sh` passes |
| P0-3 | (User) Create an unscoped API token and run the script | `spike-output/classic/*.json`, `*.headers` | G1, G3, G5 below recorded |
| P0-4 | (User) Create a scoped API token (`read:account`, `read:jira-work`) and run the script | `spike-output/scoped/*` | G2 recorded |
| P0-5 | (User) Run the read → unread round trip with the `--write` option | `spike-output/classic/mark-*.json` | G4 recorded |
| P0-6 | Anonymize the responses into fixtures. Rules in "Anonymization rules" below | `Tests/AtlassianAPITests/Fixtures/{me,my-notifications-page1,my-notifications-empty,group,mark-as-read,cloud-ids,jira-project,graphql-errors}.json` | `grep -E -i '<company domain>\|@'` on the fixtures finds only `example` values |
| P0-7 | Write up the results | `docs/api-spike-result.md`: G1 to G5, names of rate-limit-related response headers, list of `content.type` values, list of `analyticsAttributes` keys, message language | All five checks are written as "pass/fail/not applicable" in the document |
| P0-8 | (Optional) Check the version of the Electron app in use: `CFBundleShortVersionString` in the app bundle's `Info.plist` | One line in `docs/api-spike-result.md` | — |

**Script specification (`scripts/api-spike.sh`)**

- Input: environment variables `ATL_USER` (e-mail), `ATL_TOKEN`, optional `ATL_HOST` (e.g. `your-domain.atlassian.net`), arguments `--out <directory>`, `--write`
- Keep the token out of the process list: pass it as `printf 'user = "%s:%s"\n' "$ATL_USER" "$ATL_TOKEN" | curl -sS -K - ...`. Do not use `set -x`
- Common curl options: `-X POST https://home.atlassian.com/gateway/api/graphql -H 'Accept: application/json' -H 'Content-Type: application/json' -H 'Cache-Control: no-cache' -D <step>.headers -o <step>.json -w '%{http_code} %{time_total}\n'`
- Build the body with `jq -n --arg q "$QUERY" --argjson v "$VARS" '{query:$q, variables:$v}'`. `$QUERY` is the string from Appendix A
- Steps:
  1. `Me`
  2. `MyNotifications` — `{"first":5,"flat":false,"readState":"unread"}`
  3. `MyNotifications` — `{"first":5,"flat":false,"readState":null}`
  4. `MyNotifications` — `{"first":100,"flat":true,"readState":null}`, then once more with the `endCursor` from the response (pagination check)
  5. If `ATL_HOST` is set, `RetrieveCloudIDsForHostnames` — `{"hostNames":["$ATL_HOST"]}` → cloudId → call step 3 again with `"collabContextRoutingAri":"ari:cloud:platform::site/<cloudId>"`
  6. If `ATL_HOST` is set, also call step 3 against `https://$ATL_HOST/gateway/api/graphql`
  7. If the step 3 response has an item with `groupSize > 1`, `RetrieveNotificationsByGroupId`
  8. If the step 3 response has a Jira notification and a cloudId was obtained, the Jira REST project call
  9. Only with `--write`: `MarkAsRead` on the first notification id from step 2 → call step 2 again to check it is gone → `MarkAsUnread` → call step 2 again to check it is back. These calls briefly change a real notification's state, so print the target notification's message and require `y` before running
- Print a summary at the end: HTTP status per step, elapsed time, whether there were `errors`, and the latest `timestamp` of steps 3 and 5

**Check criteria**

| ID | Question | Pass condition | If it fails |
|---|---|---|---|
| G1 | Does fetching work with an unscoped token (PRE-1, R3) | Steps 1 to 3 return HTTP 200, no `errors`, and `data.me.user.accountId` is present | **Stop.** Report to the user and research the authentication path again |
| G2 | Does it also work with a scoped token (R4) | Same conditions | Login screen guidance becomes "Create an API token without scopes". If it passes, "Scoped token (`read:account`, `read:jira-work`) recommended" |
| G3 | Does the unscoped fetch return the latest notifications (R7) | The latest `timestamp` of step 3 equals the time of the latest notification at `https://home.atlassian.com/notifications` on the web | If step 5 is the latest: put P1-14 (host name hints) into Phase 1. If step 5 is not the latest either, **stop** and report |
| G4 | Do read and unread actions work | In step 9 both mutations return HTTP 200 with no `errors`, and the refetch results are as expected | **Stop.** Report with the mutation responses attached |
| G5 | Collect rate limit and language information (R6, R8) | All response headers, the language of message strings and the `content.type` values were recorded | No verdict. If messages are not in English, add a prior research task to P2-2 |

**Anonymization rules (P0-6)**: site host name → `example.atlassian.net`. cloudId, accountId, notificationId, groupId → fixed fake values of the same length (the same original always maps to the same fake value). `displayName`, `name` → `User A`, `User B`, …. E-mail → `user@example.com`. `avatarURL`, `iconUrl`, `picture` → `https://example.com/avatar.png`. Proper nouns in `title` and `message` (project names, issue titles, issue keys) → `PROJ-1`, `Sample issue title`, etc. `bodyItems[].document.data` → `"{}"`. Keep the `analyticsAttributes` keys and the `registrationProduct` and `subProduct` values as is (needed by the inference tests).

### Phase 1 — MVP (one account, list, open links, mark as read, system notifications)

Fixed values: `flat = false`, `readState = unread`, no product grouping, no filters, no settings screen. Settings use the defaults from 2.15 (with the changes in 3.2) as constants.

| ID | Task | Output | Done when |
|---|---|---|---|
| P1-1 | Package skeleton. The 5 targets from 6.1 + 2 test targets, one empty file per target. `README.md` (wording from section 7), `THIRD_PARTY_NOTICES.md`, `.gitignore` (`.build/`, `dist/`, `spike-output/`, `.DS_Store`) | `Package.swift` and others | `swift build`, `swift test` succeed |
| P1-2 | All of `AtlassianAPI` (6.2). Also implement `jiraProjectType` (called in Phase 2) | `Sources/AtlassianAPI/*`, `Tests/AtlassianAPITests/*` | Every check in 8.12 "API layer" exists as a test and passes |
| P1-3 | Models, `NotificationTransformer`, `ProductInference` (return jira for now where a Jira lookup is needed. Leave a slot for injecting `JiraProjectTypeResolving`), `ProductDisplayRules`, `NotificationLinkResolver` | `Sources/NotifierCore/Models/*`, `Transform/*` | Tests for every row of the tables in 2.5 to 2.7 pass |
| P1-4 | `FeedPaginator`, `AccountFeedFetcher` (including hint merging) | `Sources/NotifierCore/Feed/*` | The matching tests in 8.12 pass |
| P1-5 | `TokenStore` protocol, `InMemoryTokenStore` (test target), `KeychainTokenStore`, `KeyValueStoring`, `AccountStore` (add, remove, refresh, duplicate check, save) | `Sources/NotifierCore/Stores/AccountStore.swift`, `Sources/NotifierPlatform/KeychainTokenStore.swift` | `AccountStore` tests pass. Includes a test that login validation fails without `accountId` |
| P1-6 | `NotificationStore`: `refresh()`, `markRead(_:)`, `markUnread(_:)` (2.10 + 3.2), `generation` race handling, `OrderStabilizer`, `NewNotificationDetector`, `StatusSnapshot`, `StatusPresentation` | `Sources/NotifierCore/Stores/NotificationStore.swift` and others | The matching tests in 8.12 pass |
| P1-7 | `PollingScheduler`, `NetworkMonitor`, `WakeObserver` | `Sources/NotifierCore/Polling/*`, `Sources/NotifierPlatform/{NetworkMonitor,WakeObserver}.swift` | Scheduler tests pass |
| P1-8 | App shell: `AtlarmMain`, `AppDelegate`, `StatusItemController` (8.2. Right-click menu has Quit only), `PopoverController` (8.3. `behavior` fixed to `.transient`) | `Sources/Atlarm/*`, `Sources/NotifierPlatform/{StatusItemController,PopoverController}.swift` | `swift run Atlarm` shows a bell icon in the menu bar, and clicking it opens an empty popover |
| P1-9 | Views: `RootView`, `LoginView` (e-mail, token, "Create token" button → the URL in 2.16, error messages, guidance based on the G2 result), `NotificationListView`, `NotificationRowView` (avatar, message, relative time, body line, footer line, group line, read button, failure marker), `StateViews` (loading, all read, 5 error kinds), `ToolbarView` (count → open My Notifications, refresh, quit) | `Sources/NotifierUI/*` | After login, the real notification list appears in the same order as on the web |
| P1-10 | Opening links: `WorkspaceLinkOpener` (`NSWorkspace.OpenConfiguration.activates = true`). Row click → mark as read (`markAsReadOnOpen`) + open URL. Read button → remove after a 350 ms exit animation | `Sources/NotifierPlatform/WorkspaceLinkOpener.swift` | Clicking a row opens the browser, removes the row from the list, and it shows as read on the web too |
| P1-11 | `UserNotificationPresenter` (8.7), permission request, click handling. Sound comes in Phase 2 | `Sources/NotifierPlatform/UserNotificationPresenter.swift` | Mention yourself from another account and a banner appears within 60 seconds; clicking the banner opens the page |
| P1-12 | Bundle script. `scripts/bundle.sh [debug\|release]`: `swift build -c <configuration>` → create `dist/Atlarm.app/Contents/{MacOS,Resources}` → copy the executable, `Info.plist`, `AppIcon.icns` and `Resources/*` → `codesign --force --options runtime --entitlements Support/Atlarm.entitlements --sign "${CODESIGN_IDENTITY:--}" dist/Atlarm.app`. `scripts/run-dev.sh`: quit the running app → `bundle.sh debug` → `open dist/Atlarm.app`. The icon is made from a single 1024 px PNG with `sips` + `iconutil` | `scripts/bundle.sh`, `scripts/run-dev.sh`, `Support/*` | `codesign --verify --deep --strict dist/Atlarm.app` succeeds. No Dock icon when run with `open dist/Atlarm.app` |
| P1-13 | Phase 1 check (manual). Checklist: (1) wrong token → error message (2) login → list shown (3) menu bar count = list count (4) row click (5) read button (6) mark a grouped notification as read → whole group is read on the web (7) Wi-Fi off → offline icon, on → automatic recovery (8) close and reopen the lid → immediate fetch (9) after an app restart, fetching works without re-entering the token, and no banner right after launch (10) delete the item in Keychain Access → BAD_CREDENTIALS screen (11) no key input or focus problems in the popover (12) record `ps -o rss= -p <pid>` | `docs/phase1-check.md` | Results for all 12 items recorded. If (11) fails, apply the revisit condition in 5.2 |
| P1-14 | **G3 failed, so this is in Phase 1 and the field is required, not optional.** Add a "Site host name" field to the login screen → resolve the cloudId with the hint rules in 2.16 → save it to the account | `LoginView`, `AccountStore` | After adding the hint, the list matches the latest notifications on the web |
| P1-15 | Versioning (brought forward from P3-1): the git tag `vX.Y.Z` (SemVer) is the source. `bundle.sh` writes `CFBundleShortVersionString` from `git describe --tags` and `CFBundleVersion` from the commit count into `Info.plist`. `0.0.0-dev` without a tag. Start `CHANGELOG.md` ([Keep a Changelog](https://keepachangelog.com/) format, `## [Unreleased]` + Added/Changed/Fixed per version) | `Info.plist`, About screen, `CHANGELOG.md` | An app built at tag `v0.1.0` shows `0.1.0` in About |
| P1-16 | DMG creation: `scripts/make-dmg.sh <version>` → `dist/Atlarm-<version>.dmg`. `hdiutil create -format UDZO`, containing `Atlarm.app` and a `/Applications` symlink (drag-to-install). Only tools that ship with macOS, no third-party tools | `scripts/make-dmg.sh` | Opening the DMG shows the app and the Applications shortcut, and the app installed by dragging runs |

### Phase 2 — Atlassify parity

| ID | Task | Done when |
|---|---|---|
| P2-1 | `SettingsStore` (2.15 minus the items removed in 3.2), `SettingsView` (Appearance / Notifications / Menu Bar / System / Keyboard Shortcuts list / reset / version). Replace the Phase 1 constants with settings. Fetch immediately when `fetchOnlyUnreadNotifications` or `groupNotificationsByTitle` changes | Settings persist across restarts. After a reset, defaults are back |
| P2-2 | `FilterStore`, `NotificationFilter`, `FiltersView` (5 groups, count per value, Clear Filters). An active indicator on the toolbar filter button. **Prerequisite:** if messages were not in English in G5, first research whether engagement can be decided from the `content.type` and `analyticsAttributes` values in `docs/api-spike-result.md`, write the result in that document, and if possible apply that rule before the string rules. If not possible, add an "only works for English notifications" note to the engagement filter group | The 2.8 tests pass. Changing filters makes no network calls (checked with the fake client's call log). The menu bar count equals the filtered result |
| P2-3 | Grouping views: `AccountSectionView` (header, 2.16), `ProductSectionView`, group by product and alphabetical, mark the whole account as read (confirmation dialog), mark the whole product as read, collapse/expand, `showAccountHeader`. 3 toggles on the toolbar (unread only, group by product, group by title) | The 2.9 tests pass. After marking the whole account as read, everything is read on the web too |
| P2-4 | Multiple accounts: `AccountsView` (list, open profile, refresh, log out, add), `ManageAccountView` (add/remove host name hints, replace token), hourly account profile refresh. If P1-14 was not done, wire up hint storage and scoped fetches here too | Log in with 2 accounts and each one's notifications appear per account. Changing one account's token to a wrong one shows only that account as an error |
| P2-5 | Jira project type lookup (2.6): `JiraProjectTypeResolver` (host name → cloudId cache, project key → type cache. Both per account, in memory only, in-flight requests shared) | Transforming 10 notifications from the same project makes 1 REST call (fake client call log) |
| P2-6 | Keyboard: `ShortcutRouter`, `KeyEventMonitor` (`NSEvent.addLocalMonitorForEvents(matching: .keyDown)`. Only while the popover is open. Passes the event through if the first responder is an `NSText` or Cmd, Ctrl or Option is held), list focus movement and scrolling | Every row of the 2.14 table checked in the real app |
| P2-7 | `GlobalHotKey` (8.9) + settings | `Cmd+Shift+G` opens and closes it while another app is in front. With the setting off, it does not respond |
| P2-8 | `LoginItemController` (8.8) + settings | Installed in `/Applications`, turning it on and logging in again launches the app automatically. Turning it off in System Settings shows the app's toggle as off too |
| P2-9 | 4 status icon variants, `showNotificationsCountInTray`, `useUnreadActiveIcon`, the full right-click menu (8.2), reset app (confirmation dialog → the reset in 6.4) | The 2.12 tests pass. Both right click and Control-click show the menu |
| P2-10 | `SystemSoundPlayer` + volume, `openLinks` (background: `activates = false`), `keepWindowOnBlur`, `theme` (`NSApp.appearance`) | Behavior changes when each setting changes |
| P2-11 | `delayNotificationState` (2.10), read action failure markers (warning icon and description on the row; failure records for notifications missing from the next successful fetch are cleaned up) | Disconnect the network and mark as read → the row is restored with a warning. Reconnect and retry → on success the warning disappears |
| P2-12 | Localization: `Support/Resources/en.lproj/Localizable.strings`, `ko.lproj/Localizable.strings`. All view strings via `String(localized:)`. `bundle.sh` copies the `.lproj` directories | Every screen checked with the system language set to Korean and English. No missing keys |
| P2-13 | Rate limits and power: show 429 handling (8.6) in the view ("Will try again shortly"). App Nap measurement — with the popover closed, log fetch start times with `os.Logger` for 1 hour and look at the intervals. If the maximum interval exceeds 120 seconds, hold `ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "notification polling")` for the lifetime of `PollingScheduler`. If not, do not apply it and only record the measurements in `docs/phase2-check.md` | The measurements and the decision are in the document |
| P2-14 | Parity check: verify 2.4 to 2.16 of section 2 item by item in the real app. Memory measurement — one account, 100+ notifications, open and close the popover, then after 10 minutes `ps -o rss= -p <pid>` and `footprint <pid>`. If above 60 MB, apply "release after close" from 8.3 and measure again | Results per item and the measurements in `docs/phase2-check.md`, side by side with the Electron app's measurements under the same conditions |

### Phase 3 — Distribution

| ID | Task | Done when |
|---|---|---|
| P3-0 | (User) Choose option A or B (8.11). For option A, join the Apple Developer Program, get a "Developer ID Application" certificate and run `xcrun notarytool store-credentials <profile name>` | A Developer ID shows up in `security find-identity -v -p codesigning` |
| P3-1 | Moved to P1-15. Here, write up the release procedure in `docs/RELEASING.md`: move Unreleased in `CHANGELOG.md` to the new version → commit → push the tag | Release `v0.1.1` once by following the document |
| P3-2 | (Option A) `scripts/release.sh`: `bundle.sh release` → `codesign --force --options runtime --timestamp --entitlements Support/Atlarm.entitlements --sign "$DEVELOPER_ID" dist/Atlarm.app` → `ditto -c -k --keepParent dist/Atlarm.app dist/Atlarm.zip` → `xcrun notarytool submit dist/Atlarm.zip --keychain-profile "$NOTARY_PROFILE" --wait` → `xcrun stapler staple dist/Atlarm.app` → build the zip again as `dist/Atlarm-<version>.zip` | `spctl --assess --type execute -vv dist/Atlarm.app` reports `accepted`, `source=Notarized Developer ID`. Downloaded in a browser on another Mac, it runs without warnings |
| P3-3 | (Option B, kept for developers even with option A) `scripts/install.sh`: `bundle.sh release` → quit the running app → replace `/Applications/Atlarm.app` → launch | One `./scripts/install.sh` in a clean clone installs and launches it |
| P3-4 | `docs/INSTALL.md` (Korean): installation, creating an API token (reflecting the G2 result, with guidance on setting the expiry date), first login, notification permission, launch at login, how to update, how to uninstall (app, `defaults delete <bundle id>`, Keychain item) | A colleague finishes installation and login using only the document |
| P3-5 | Add migration guidance to `docs/INSTALL.md`: quit the existing Electron app → remove it from login items in System Settings → install the new app → enter the token again (the old app's token cannot be migrated) → delete the old app. State that running both shows every notification twice and shares the API limit | The document has the five steps |
| P3-6 | First release: tag, create a GitHub Release, attach the DMG (a notarized DMG instead of a zip for option A) (upload on the web, or `brew install gh` then `gh release create`). Run `scripts/api-spike.sh` before the release | The file is on the Release page, and it downloads and runs with a collaborator account |
| P3-7 | GitHub Actions release automation (now required): `v*` tag push → `swift test` on a `macos` runner → `bundle.sh release` → (signing and notarization for option A) → `make-dmg.sh` → create a GitHub Release with that version's section of `CHANGELOG.md` as the body, DMG attached. PRs run only `swift build` and `swift test`. The repository is public, so there is no runner cost (confirm that public repositories are free before running) | One tag push creates a DMG and release notes on the Release page |
| P3-8 | Write the revisit conditions in 8.10 into the "Roadmap" of `README.md` | The conditions are in the document |

---

## 10. Open questions

| # | Item | When it gets resolved |
|---|---|---|
| U1 | Whether the notifications GraphQL API still works with API tokens (PRE-1), and the source of the "2026-10-31" claim (R3). The original post on community.atlassian.com was not read | P0-3 (G1). **Resolved:** works with an unscoped token |
| U2 | Whether scoped tokens are supported (R4) | P0-4 (G2) |
| U3 | Whether the user's tenant returns the latest notifications without `collabContextRoutingAri` (R7) | P0-3 (G3). **Resolved:** it returns none; routing is always on |
| U4 | Whether notification messages arrive translated according to the account language (R8) | P0-3 (G5). **Resolved:** they do |
| U5 | Per-query rate limit cost, rate-limit-related response headers (R6) | P0-3 (G5) |
| U6 | Which upstream version the current fork is based on and which fork-only features it has (R13) | P0-8, user confirmation |
| U7 | Colleagues' macOS version distribution and whether anyone uses an Intel Mac (5.1, 8.11) | User confirmation. Before Phase 3 |
| U8 | Whether any recipient will not install developer tools (8.11) | User confirmation. P3-0 |
| U9 | Whether an API to open/close the window from code was added to `MenuBarExtra` after the macOS 15 SDK (5.2) | When a revisit condition comes up |
| U10 | How much App Nap actually delays this app's polling (R11) | P2-13 |
| U11 | Whether `entity.iconUrl` (issue type icons on the site domain, etc.) can be fetched without authentication. If not, fall back to product symbols | P1-9 |
| U12 | Trademark and existing-app conflicts for the name candidates (R14) | User judgment |
| U13 | Whether `swift build` can do multi-architecture builds with only Command Line Tools (8.11) | Only if U7 finds an Intel Mac |
| U14 | The 60 MB memory target is an estimate made before measuring | P1-13, P2-14 |

---

## Appendix A. Full GraphQL documents (copy as is)

Source: `src/renderer/utils/api/client.graphql` and the codegen output `src/renderer/utils/api/graphql/generated/graphql.ts`. Below is the form actually sent (operation + required fragments in one string). Indentation and line breaks do not matter, but do not change a single character of fields or arguments.

### A.1 Queries

```graphql
query Me {
  me {
    user {
      accountId
      name
      picture
    }
  }
}
```

variables: none (`{}` or the key omitted).

```graphql
query MyNotifications($readState: InfluentsNotificationReadState, $flat: Boolean = true, $first: Int, $after: String, $collabContextRoutingAri: String) {
  notifications {
    unseenNotificationCount(collabContextRoutingAri: $collabContextRoutingAri)
    notificationFeed(
      flat: $flat
      first: $first
      after: $after
      filter: { readStateFilter: $readState }
      collabContextRoutingAri: $collabContextRoutingAri
    ) {
      pageInfo {
        hasNextPage
        endCursor
      }
      nodes {
        ...AtlassianNotification
      }
    }
  }
}
fragment AtlassianNotification on InfluentsNotificationHeadItem {
  groupId
  groupSize
  additionalActors {
    displayName
    avatarURL
  }
  headNotification {
    ...AtlassianHeadNotification
  }
}
fragment AtlassianHeadNotification on InfluentsNotificationItem {
  notificationId
  timestamp
  readState
  category
  content {
    type
    message
    url
    bodyItems {
      appearance
      author {
        actorType
        ari
        avatarURL
        displayName
      }
      document {
        data
        format
      }
    }
    entity {
      title
      iconUrl
      url
    }
    path {
      title
      iconUrl
      url
    }
    actor {
      displayName
      avatarURL
    }
  }
  analyticsAttributes {
    key
    value
  }
}
```

variables example: `{"first": 100, "after": null, "flat": false, "readState": "unread", "collabContextRoutingAri": "ari:cloud:platform::site/<cloudId>"}`. Omit the `after` and `collabContextRoutingAri` keys when there is no value. `readState` is `null` for a fetch of all notifications.

Do not drop `bodyItems`. Comment in the original `client.graphql`: this field must be present so that Confluence "shared a page with you" notifications are not missing from the results, and so that `content.url` and `entity.url` of Confluence "Live Document" notifications are filled in (the original author notes they do not know why).

```graphql
query RetrieveNotificationsByGroupId($groupId: String!, $first: Int, $readState: InfluentsNotificationReadState, $collabContextRoutingAri: String) {
  notifications {
    notificationGroup(
      groupId: $groupId
      first: $first
      filter: { readStateFilter: $readState }
      collabContextRoutingAri: $collabContextRoutingAri
    ) {
      nodes {
        ...GroupNotificationDetails
      }
    }
  }
}
fragment GroupNotificationDetails on InfluentsNotificationItem {
  notificationId
  readState
}
```

variables: `{"groupId": "<groupId>", "first": <groupSize>, "readState": "unread" or null, "collabContextRoutingAri": ...}`.

```graphql
query RetrieveCloudIDsForHostnames($hostNames: [String!]!) {
  tenantContexts(hostNames: $hostNames) {
    cloudId
    hostName
  }
}
```

variables: `{"hostNames": ["your-domain.atlassian.net"]}`.

### A.2 Mutations

```graphql
mutation MarkAsRead($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByIdsAsRead(
      ids: $notificationIDs
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}
```

```graphql
mutation MarkAsUnread($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByIdsAsUnread(
      ids: $notificationIDs
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}
```

variables: `{"notificationIDs": ["<id>", ...], "collabContextRoutingAri": ...}`. The variable name is `notificationIDs` (ending in uppercase `IDs`) and the argument name is `ids`.

### A.3 Jira REST

```
GET https://api.atlassian.com/ex/jira/{cloudId}/rest/api/3/project/{projectKey}
```

Only `projectTypeKey` in the response is used.

### A.4 Documents Atlassify defines but does not use (not ported. Reference only)

```graphql
mutation MarkGroupAsRead($groupId: String!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByGroupIdAsRead(
      groupId: $groupId
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}

mutation MarkGroupAsUnread($groupId: String!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByGroupIdAsUnread(
      groupId: $groupId
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}

query RetrieveJiraProjectTypes($cloudId: ID!, $keys: [String!]!) {
  jira {
    issuesByKey(cloudId: $cloudId, keys: $keys) {
      key
      summary
      projectField {
        project {
          name
          projectTypeName
          projectType
        }
      }
    }
  }
}
```

Why they are not used (source comments): group-level mutations behave differently per product, and the GraphQL project type lookup has scope and permission problems, so REST is used instead.

### A.5 Response shapes and nullability

Based on the codegen types. `?` means nullable.

```
Me:
  data.me.user { accountId: String, name: String, picture: String }

MyNotifications:
  data.notifications? {
    unseenNotificationCount: Int
    notificationFeed {
      pageInfo { hasNextPage: Bool, endCursor: String? }
      nodes: [ {
        groupId: String
        groupSize: Int
        additionalActors: [ { displayName: String?, avatarURL: String? } ]
        headNotification {
          notificationId: String
          timestamp: String            // ISO 8601. Parse both with and without fractional seconds
          readState: "read" | "unread"
          category: "direct" | "watching"
          content {
            type: String
            message: String
            url: String?
            bodyItems: [ ... ]?        // not decoded
            entity: { title: String?, iconUrl: String?, url: String? }?
            path: [ { title: String?, iconUrl: String?, url: String? } ]?
            actor { displayName: String?, avatarURL: String? }
          }
          analyticsAttributes: [ { key: String?, value: String? } ]?
        }
      } ]
    }
  }

RetrieveNotificationsByGroupId:
  data.notifications? { notificationGroup { nodes: [ { notificationId: String, readState } ] } }

MarkAsRead / MarkAsUnread:
  data.notifications? { markNotificationsByIdsAsRead / markNotificationsByIdsAsUnread }   // return value unused. Success if HTTP 200 and no errors

RetrieveCloudIDsForHostnames:
  data.tenantContexts: [ { cloudId: String?, hostName: String? }? ]?

Common:
  errors: [ { message: String, ... } ]?       // treated as failure if present
  extensions.notifications.response_info.responseSize: Int   // only in the types, unused
```

If `readState` or `category` has an unknown value, do not fail decoding; treat it as `unread` and `direct` respectively (R1).

---

## Appendix B. Sources used in the research

| Source | What was checked |
|---|---|
| Atlassify source (commit above) | All of section 2 and Appendix A |
| https://github.com/setchy/atlassify/issues/3207 | History of `collabContextRoutingAri` (R1, R7) |
| https://github.com/setchy/atlassify/issues/2837, https://github.com/setchy/atlassify/pull/2818 | Record that scoped token support is blocked (R4) |
| https://github.com/setchy/atlassify/issues/1077 | List of notifications API limitations (R1, R2) |
| https://developer.atlassian.com/platform/atlassian-graphql-api/graphql/ | Endpoint guidance, cost-based rate limit (10,000 points per minute), 429 and RETRY-AFTER, no retry on 5xx (R6) |
| https://developer.atlassian.com/changelog/ (viewed 2026-12-09) | Announcement on 2026-12-04, "API tokens will be revoked after 90 days of inactivity" (effective 2027-03-01). No announcement ending GraphQL use with API tokens (R3, R5) |
| https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/ | Token expiry 1 to 365 days, scoped tokens go through `api.atlassian.com`, no end date for unscoped tokens (R4, R5) |
| https://community.developer.atlassian.com/t/api-tokens-without-scopes-are-being-deprecated/92510 | No official answer on an end date for unscoped tokens (R3) |
| community.atlassian.com | **Fetch failed (HTTP 429).** The original post for R3 could not be checked |
