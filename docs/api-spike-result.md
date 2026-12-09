# Phase 0 API check: results (P0-7)

- Run: 2026-12-09, `scripts/api-spike.sh` with an unscoped (classic) API token, read-only (no `--write`)
- Tenant: one Atlassian Cloud site. Account language: Korean
- Raw output stays in `spike-output/classic/` (git-ignored, contains real account data). Nothing
  below contains real ids, names, host names or message text. The anonymized captures are in
  `Tests/AtlassianAPITests/Fixtures/` (see the README there)

## Results by step

| Step | Call | HTTP | `errors` | Notifications returned |
|---|---|---|---|---|
| 1 | `Me` | 200 | none | — (`accountId` present) |
| 2 | `MyNotifications` unread, unscoped | 200 | none | 0 |
| 3 | `MyNotifications` all, unscoped | 200 | none | 0 |
| 4a | `MyNotifications` flat, `first: 100`, unscoped | 200 | none | 0 (page 2 not run) |
| 5a | `RetrieveCloudIDsForHostnames` | 200 | none | — (cloudId resolved) |
| 5b | Step 3 with `collabContextRoutingAri` | 200 | none | 5 (the newest a few minutes old at run time) |
| 6 | Step 3 against `https://<site>/gateway/api/graphql`, unscoped | 200 | none | 0 |
| 7, 8 | Group lookup, Jira REST project | — | — | Not run (step 3 had no notifications) |
| 9 | `MarkAsRead` / `MarkAsUnread` round trip | — | — | Not run (no `--write`) |

Every call answered in 0.09 to 0.5 seconds.

## Checks

| ID | Result | Detail |
|---|---|---|
| G1 | **Pass** | Steps 1 to 3: HTTP 200, no `errors`, `data.me.user.accountId` present. PRE-1 holds: the notifications API still accepts an unscoped API token with Basic auth. This also shows the "API tokens stop working for notifications after 2026-10-31" claim (R3) is false at least for this tenant and token |
| G2 | **Not run** | Needs a run with a scoped token (`--scoped`, P0-4) |
| G3 | **Fail** | Unscoped calls (steps 2, 3, 4a and the site endpoint in step 6) returned no notifications at all, while the routed call (step 5b) returned the current ones. R7 is confirmed for this tenant: it only answers calls routed with `collabContextRoutingAri`. The script printed `SKIP` for this run because of a bug (it only compared timestamps when step 3 was non-empty); fixed so that an empty step 3 with a non-empty step 5 is `FAIL` |
| G4 | **Not run** | Needs a run with `--write` (P0-5) |
| G5 | **Recorded** | See below. Messages are not in English (R8 confirmed) |

## G5 details

**Message language.** Messages follow the account language (Korean here). All 5 messages
contained non-ASCII text and none matched Atlassify's English engagement rules (` mentioned `,
` replied `, ` reacted … to your `).

**`content.type` values seen:** `created` (2), `updated` (2), `mentioned` (1).

**`analyticsAttributes` keys seen** (on every notification): `messageTemplateId`,
`messageTriggerId`, `cloudId`, `objectResourceId`, `registrationProduct`, `registrationName`,
`registrationOwner`, `servedBy`. There was **no `subProduct`**.

| `content.type` | `messageTemplateId` | `registrationName` | What it was |
|---|---|---|---|
| `created` | `jira-issue-comment` | `streamhub-jira-comment-create` | New comment on a Jira work item |
| `updated` | `jira-issue-update` | `streamhub-jira-issue-update` | Jira work item updated |
| `mentioned` | `jira-issue-mention` | `streamhub-jira-comment-mention` | Mention in a Jira comment |

All five had `registrationProduct = jira`, `registrationOwner = jira-pulsar`,
`servedBy = post-office`.

**Response headers** (names only, seen on every call unless noted): `access-control-expose-headers`,
`alt-svc` (6 of 7), `atl-request-id`, `atl-traceid`, `cache-control`, `content-length`,
`content-type`, `date`, `expires`, `nel`, `pragma`, `referrer-policy`, `report-to`, `server`,
`server-timing`, `set-cookie` (1 of 7), `strict-transport-security`, `vary` (1 of 7), `via`,
`x-amz-cf-id`, `x-amz-cf-pop`, `x-cache`, `x-content-type-options`, `x-frame-options`,
`x-trace-id`, `x-xss-protection`. **No rate-limit headers** (nothing like `x-ratelimit-*` or
`retry-after`) on successful responses. Per-query cost (U5) is still unknown.

**Other shapes worth noting**

- An empty page came back with `hasNextPage: false` and `endCursor: null`. A non-empty page had
  `hasNextPage: true` and an `endCursor` equal to the last notification id
- `notificationId` and `endCursor` are base64 of `trigger ARI|user ARI|timestamp`. They embed the
  accountId, so they must be anonymized like any other id
- `groupId` is the ARI of the Jira work item (`ari:cloud:jira:<cloudId>:issue/<id>`)
- `entity.iconUrl` can be site-relative (`/rest/api/2/universal_avatar/…`) instead of absolute
- `bodyItems` was `null` for `updated` notifications and had one `PRIMARY` ADF item with a `null`
  author for comment and mention notifications

P0-8 (version of the Electron app in use) was not recorded.

## What changed in the design

**Routing is the default (G3, R7, P1-14 promoted).** Without `collabContextRoutingAri` this tenant
returns nothing, and there is no known way to tell affected tenants apart, so routing is no longer
an optional hint:

- Sign-in asks for the site host name (`your-site.atlassian.net`) together with the e-mail and
  token. The app resolves the cloudId with `RetrieveCloudIDsForHostnames` and stores it on the
  account. A host name that does not resolve is rejected at sign-in
- Every `MyNotifications` call carries the routing ARI. There is no unscoped fetch any more; with
  several sites on one account, each site is fetched and the results merged (plan 2.4)
- Read actions are routed too: the URL host is matched against the account's sites first, then the
  site the notification was fetched from, then the account's first site (plan 2.10 step 3 no longer
  falls back to an unscoped call)
- Accounts saved by earlier builds have no site. They show a "Site address needed" error that asks
  the user to sign out and sign in again. Adding a site without signing in again comes with the
  account management screen (P2-4)
- The data model keeps a list of sites per account, so multiple sites stay possible

**Engagement does not depend on English text where structured fields exist (G5, R8, P2-2
prerequisite).** A mention is `content.type == "mentioned"` or `messageTemplateId ==
"jira-issue-mention"`; a comment is `messageTemplateId == "jira-issue-comment"`. These are checked
before Atlassify's English message rules. If neither matches, engagement is unknown (nil) instead
of a guess. Only the values above were seen, all from Jira; no structured signal for reactions or
for Confluence, Bitbucket and other products has been observed yet. Note that this counts a new
Jira comment as `comment`, while Atlassify's English rule only counts messages containing
` replied `.

**Known limitations for non-English accounts** (unchanged rules, they degrade to a neutral value):

- Product inference for `registrationProduct = post-office` (Rovo Dev rules) matches English
  messages only. Otherwise the product is `atlassian`
- Actor kind: the `Automation for` prefix and the Bitbucket `Rovo Dev` rules are English. Otherwise
  the actor counts as a user
- The Compass `a scorecard` rules are English. Otherwise the avatar is round and the actor a user
- `category` (direct, watching) and `readState` are structured fields and are not affected

**Product inference needs the Jira project type lookup.** Without `subProduct`, every Jira
notification takes the project type path in plan 2.6. Phase 1 shows these as Jira; telling Jira
Service Management and Jira Product Discovery apart needs P2-5.

## Open items

| Item | How to close it |
|---|---|
| G2: do scoped tokens work (R4) | Run `scripts/api-spike.sh --scoped` with a token scoped to `read:account`, `read:jira-work`. Until then the sign-in screen asks for a token without scopes |
| G4: read and unread mutations, with routing | Run with `--write` and the site host name set. The app now sends the routing ARI on mutations too, so the round trip should be checked routed |
| Pagination (step 4 page 2) | Unscoped on this tenant, so it returned nothing. Check paging on a routed fetch with more than 100 notifications |
| Group lookup (step 7) and Jira REST project (step 8) | Not reached because step 3 was empty. Run again once the script follows the routed result |
| Structured engagement values for other products and for reactions | Record `content.type` and `messageTemplateId` from Confluence, Bitbucket and reaction notifications |
| Rate-limit cost per query (U5) | No headers on success. Only visible on HTTP 429 |
