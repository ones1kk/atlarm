# Fixtures

Two kinds of files live here:

- **Captured.** Real responses from the Phase 0 run (`scripts/api-spike.sh`, unscoped token,
  2026-12), anonymized with the P0-6 rules in `docs/plan.md` section 9. Structure, key order,
  nullability, array lengths, enum values and value shapes are kept as sent.
- **Synthetic.** Written by hand from the response shapes in `docs/plan.md` section 2 and
  Appendix A.5, for responses Phase 0 did not capture (G4 was not run) and for edge cases the
  captured data does not contain.

Hosts and e-mails use only `example.atlassian.net`, `example.com` and `user@example.com`.

| File | Kind | Operation | Notes |
|---|---|---|---|
| `me.json` | Captured | `Me` | |
| `me-missing-account-id.json` | Synthetic | `Me` | 200 with `user: null` |
| `my-notifications-page1.json` | Captured | `MyNotifications` | Step 5b of the spike: `flat: false`, `readState: null`, routed with `collabContextRoutingAri`. 5 grouped Jira notifications (`content.type` `created`, `updated`, `mentioned`), `bodyItems` present or null, a site-relative `entity.iconUrl`, no `subProduct` attribute, `hasNextPage: true` with an `endCursor` equal to the last notification id |
| `my-notifications-edge-cases.json` | Synthetic | `MyNotifications` | Bitbucket, Confluence with null `entity`/`path`/`url`/`analyticsAttributes`, unknown enum values, timestamps with and without fractional seconds |
| `my-notifications-empty.json` | Captured | `MyNotifications` | Step 3 of the spike: the unscoped fetch on a tenant that only answers routed calls. `hasNextPage: false`, `endCursor: null` |
| `group.json` | Synthetic | `RetrieveNotificationsByGroupId` | |
| `mark-as-read.json` | Synthetic | `MarkAsRead` | |
| `cloud-ids.json` | Captured | `RetrieveCloudIDsForHostnames` | |
| `cloud-ids-edge-cases.json` | Synthetic | `RetrieveCloudIDsForHostnames` | A null entry, a null `cloudId` and a mixed-case host name |
| `jira-project.json` | Synthetic | Jira REST project | Only `projectTypeKey` is used |
| `graphql-errors.json` | Synthetic | any | HTTP 200 with `errors` and `data: null` |

## How the captured files were anonymized

Each original value maps to the same fake value everywhere it appears.

| Field | Replacement |
|---|---|
| Site host name (in URLs and `hostName`) | `example.atlassian.net` |
| cloudId (also inside ARIs and `analyticsAttributes`) | `00000000-0000-0000-0000-00000000c10d` |
| accountId | `000000:00000000-0000-0000-0000-000000000001` (same length) |
| `notificationId`, `endCursor` | Base64 of `trigger ARI\|user ARI\|timestamp`. Decoded, each part replaced (64-hex trigger hash → `000…0N`, accountId and timestamp as above), encoded again. Same length as the original |
| `groupId`, `objectResourceId`, `messageTriggerId` | ARI kept, ids replaced: issue ids `10001…`, comment ids `20001…`, trigger hashes `000…0N` |
| Issue keys in URLs and `path[].title` | `PROJ-1`, `PROJ-2`, … |
| `entity.title` | `Sample issue title N` |
| `content.message` | `Sample localized message N`. The originals were not in English, so the fake text deliberately matches none of the English engagement rules |
| `displayName`, `name` | `User A` (the signed-in user), `User B`, … |
| `avatarURL`, `picture` | `https://example.com/avatar.png` |
| `entity.iconUrl` | Same path on `example.atlassian.net` with the avatar id set to `10000`. A site-relative URL stays relative |
| `bodyItems[].document.data` | `"{}"` |
| Timestamps | Shifted by a fixed offset, format kept (milliseconds, `Z`) |
| `unseenNotificationCount` of the non-empty page | `42` |

Kept as sent: `content.type`, `category`, `readState`, `groupSize`, the number of
`additionalActors`, URL query parameters other than ids, `extensions`, and the
`analyticsAttributes` keys with the values of `messageTemplateId`, `registrationProduct`,
`registrationName`, `registrationOwner` and `servedBy` (needed by the inference tests).
