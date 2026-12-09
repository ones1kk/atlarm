# scripts

Developer scripts. Run them from anywhere; each script finds the repository root on its own.

| Script | Purpose |
|---|---|
| [`bundle.sh`](#bundlesh--build-the-app-bundle) | Build `dist/Atlarm.app` from the SwiftPM executable |
| [`run-dev.sh`](#run-devsh--rebuild-and-relaunch) | Quit a running Atlarm, rebuild the debug bundle and open it |
| [`make-dmg.sh`](#make-dmgsh--build-the-disk-image) | Pack `dist/Atlarm.app` into a drag-to-install DMG |
| [`version.sh`](#versionsh--version-from-git) | Print the app version derived from git tags |
| [`make-icon.swift`](#make-iconswift--generate-the-app-icon) | Generate `Support/AppIcon.png` |
| [`api-spike.sh`](#api-spikesh--phase-0-api-check) | Check the Atlassian notifications API with a real token |

Requirements: macOS 14 or later with the Xcode Command Line Tools (`xcode-select --install`).
`api-spike.sh` also needs `jq` (`brew install jq`).

## bundle.sh — build the app bundle

```sh
./scripts/bundle.sh            # debug build
./scripts/bundle.sh release    # release build
```

Plan task P1-12. Steps:

1. `swift build -c <debug|release> --product Atlarm`
2. Create `dist/Atlarm.app/Contents/{MacOS,Resources}` and copy the executable
3. Copy `Support/Info.plist` and set `CFBundleShortVersionString` and `CFBundleVersion` from
   `version.sh` with `PlistBuddy`
4. Build `AppIcon.icns` from `Support/AppIcon.png` with `sips` and `iconutil` (there is no asset
   catalog compiler without Xcode)
5. Copy `Support/Resources/` (the `.lproj` localizations) into `Contents/Resources/`. SwiftPM
   `resources:` are not used because SwiftPM would put a resource bundle at the top level of the
   `.app`, which breaks code signing (plan 5.3)
6. Sign with Hardened Runtime and `Support/Atlarm.entitlements`

Environment:

- `CODESIGN_IDENTITY` — signing identity. Ad-hoc (`-`) when unset. An ad-hoc signature changes on
  every build, so macOS asks again for Keychain access after each rebuild. A self-signed
  certificate created once and passed here avoids that (plan R10)

Check the result with `codesign --verify --deep --strict dist/Atlarm.app`.

## run-dev.sh — rebuild and relaunch

```sh
./scripts/run-dev.sh
```

Quits a running Atlarm (AppleScript `quit`, then `pkill` if needed, waiting up to 5 seconds),
runs `bundle.sh debug` and opens `dist/Atlarm.app`. Use this instead of `swift run Atlarm` when you
need system notifications: they need a real app bundle and are turned off under `swift run`.

## make-dmg.sh — build the disk image

```sh
./scripts/bundle.sh release
./scripts/make-dmg.sh            # version from version.sh
./scripts/make-dmg.sh 0.1.0      # explicit version
```

Plan task P1-16. Produces `dist/Atlarm-<version>.dmg` containing `Atlarm.app` and an
`Applications` symlink for drag-to-install. The app is copied with `ditto` so the code signature
stays intact, and the image is created with `hdiutil create -format UDZO`. Only tools that ship
with macOS are used. Fails if `dist/Atlarm.app` does not exist yet.

The app is not notarized yet, so a DMG downloaded from the internet triggers the Gatekeeper
warning described in [docs/INSTALL.en.md](../docs/INSTALL.en.md).

## version.sh — version from git

```sh
./scripts/version.sh short   # CFBundleShortVersionString
./scripts/version.sh build   # CFBundleVersion
```

Plan task P1-15. Git tags `vX.Y.Z` (SemVer) are the source of the version.

- `short`: `git describe --tags --match 'v[0-9]*'` without the leading `v`, e.g. `0.1.0` on a
  tagged commit or `0.1.0-3-gabc1234` after it. `0.0.0-dev` when there is no tag
- `build`: the number of commits on `HEAD`. `0` outside a git checkout

## make-icon.swift — generate the app icon

```sh
swift scripts/make-icon.swift [design] [output]
swift scripts/make-icon.swift wordmark Support/AppIcon.png
```

Draws the app icon as a 1024 px PNG using Core Graphics paths only. SF Symbols may not be used in
app icons, and the icon must not contain Atlassian marks or resemble them. `design` picks one of:

| Design | Look |
|---|---|
| `classic` (default) | White bell with a red dot on a blue rounded square |
| `monogram` | Bold "A" standing on a bell rim with a clapper, ringing, on a sunset orange square |
| `alarm` | Red twin-bell alarm clock on a cream square |
| `pulse` | Glowing dot sending out notification waves on a graphite square |
| `letter` | White bold "A" on a flat near-black square |
| `wordmark` | White bold "Atlarm" on a flat near-black square. **The committed icon** |

`output` defaults to `Support/AppIcon.png`. The output is committed; rerun this only when the
design changes. `bundle.sh` turns the PNG into `AppIcon.icns`.

## api-spike.sh — Phase 0 API check

Checks that the Atlassian notifications GraphQL API still works with an API token (Basic auth),
and collects raw responses for fixtures and the result document (`docs/api-spike-result.md`).
The specification and check criteria are in Phase 0 of [docs/plan.md](../docs/plan.md) section 9.
Keep running it before releases as a check that the API has not changed (plan R1).

### Running

```sh
# P0-3: unscoped API token → spike-output/classic/
./scripts/api-spike.sh

# P0-4: scoped API token (read:account, read:jira-work) → spike-output/scoped/
./scripts/api-spike.sh --scoped

# P0-5: read → unread round trip (unscoped token) → spike-output/classic/mark-*.json
./scripts/api-spike.sh --write
```

The script asks for the e-mail, the API token and (optionally) the site host name. The token is
not shown while you type it. You can also pass them as the environment variables `ATL_USER`,
`ATL_TOKEN` and `ATL_HOST`, but typing the token at the prompt is recommended so it does not end up
in the shell history. Setting `ATL_HOST` to an empty value (`ATL_HOST= ./scripts/api-spike.sh`)
skips the host name prompt and steps 5, 6 and 8.

`--out <name>` changes the output location to `spike-output/<name>/`. Each run deletes the previous
result files in that directory.

Create a token at <https://id.atlassian.com/manage-profile/security/api-tokens>.

### How the token is handled

- Credentials reach curl as a config file on standard input (`curl -K -`), so they do not show up
  in the process list (`ps`)
- The token variables are un-exported, so they are not in the environment of curl or jq either
- The token is never written to a file. `spike-output/` holds only responses and request bodies
  (query, variables)
- Step 6 (the site endpoint call) sends credentials only when the host name is `*.atlassian.net`

### Steps

| Step | Call | File name |
|---|---|---|
| 1 | `Me` | `me` |
| 2 | `MyNotifications`, 5 unread | `notifications-unread` |
| 3 | `MyNotifications`, 5 of all | `notifications-all` |
| 4 | `MyNotifications`, 100 flat + the next page | `notifications-flat-page1`, `notifications-flat-page2` |
| 5 | Host name → cloudId, then step 3 again with `collabContextRoutingAri` | `cloud-ids`, `notifications-all-routed` |
| 6 | Step 3 against `https://<host name>/gateway/api/graphql` | `notifications-all-site-endpoint` |
| 7 | `RetrieveNotificationsByGroupId` if step 3 has a grouped notification | `group` |
| 8 | Jira REST project if step 3 has a Jira notification and there is a cloudId | `jira-project` |
| 9 | Only with `--write`. Show the target notification's message and wait for `y`, then `MarkAsRead` → refetch → `MarkAsUnread` → refetch | `mark-as-read`, `mark-recheck-after-read`, `mark-as-unread`, `mark-recheck-after-unread` |

Each step produces `<name>.json` (response body), `<name>.headers` (response headers) and
`<name>.request.json` (request body). The run also writes `steps.tsv` (HTTP status, time and
errors per step), `summary.txt` (the summary printed on screen), and for G5 `content-types.txt`,
`analytics-keys.txt`, `products.txt`, `messages.txt` and `header-names.txt`.

In step 9, the call that marks the notification as unread again is always sent, even if an error
happens after marking it as read. If it could not be restored or the run stopped midway, a warning
is printed; mark that notification as unread at <https://home.atlassian.com/notifications>.

### Checks

At the end, G1 to G5 are printed as `PASS` / `FAIL` / `SKIP` (not checked in this run) /
`MANUAL` (needs a person to confirm) with a one-line reason. The exit status is 1 if any check is
`FAIL`.

| Check | Question | Pass condition | Checked by |
|---|---|---|---|
| G1 | Does fetching work with an unscoped token | Steps 1 to 3 return HTTP 200, no `errors`, `data.me.user.accountId` present | Run without `--scoped` |
| G2 | Does it also work with a scoped token | Same as G1 | `--scoped` |
| G3 | Does the unscoped fetch return the latest notifications | The latest notification of step 3 is the same as the latest in My Notifications on the web | Every run |
| G4 | Do read and unread actions work | Both mutations return HTTP 200 with no `errors`, and the notification leaves and comes back on refetch | `--write` |
| G5 | Were rate limit and language details collected | Response headers, notification messages and `content.type` were recorded | Every run |

- G3: it is `FAIL` automatically when step 3 (unscoped) returns no notifications but step 5 (with
  `collabContextRoutingAri`) does, or when step 5 is newer than step 3. `SKIP` only when neither
  returns notifications. Otherwise the script shows the time and message of the latest
  notification from step 3 and asks whether it matches the web view. Pressing Enter leaves it as
  `MANUAL`. The app always sends `collabContextRoutingAri`, so a `FAIL` here is expected on
  affected tenants and is not a blocker
- G5: the reason line lists how many messages contain non-ASCII characters, how many match the
  English engagement rules (` mentioned `, ` replied `, ` reacted ... to your `), and the names of
  rate-limit-related headers. Check the message language yourself by opening `messages.txt`

Copy the results into `docs/api-spike-result.md` (P0-7). `spike-output/` contains account data and
must not be committed (it is in `.gitignore`).
