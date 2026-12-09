# Fixtures

**Synthetic.** Every file here was written by hand from the response shapes in
`docs/plan.md` section 2 and Appendix A.5. None of them is a captured API response.

Replace them with anonymized real responses after Phase 0 (P0-6), following the
anonymization rules in `docs/plan.md` section 9 ("익명화 규칙"). Keep using only
`example.atlassian.net`, `example.com` and `user@example.com` for hosts and e-mails.

| File | Operation | Notes |
|---|---|---|
| `me.json` | `Me` | |
| `me-missing-account-id.json` | `Me` | 200 with `user: null` |
| `my-notifications-page1.json` | `MyNotifications` | Group head with 3 updates, Bitbucket, Confluence with null `entity`/`path`/`url`/`analyticsAttributes`, unknown enum values, timestamps with and without fractional seconds |
| `my-notifications-empty.json` | `MyNotifications` | Empty page, `hasNextPage` still `true` (matches the documented API quirk) |
| `group.json` | `RetrieveNotificationsByGroupId` | |
| `mark-as-read.json` | `MarkAsRead` | |
| `cloud-ids.json` | `RetrieveCloudIDsForHostnames` | Includes a null entry and a mixed-case host name |
| `jira-project.json` | Jira REST project | Only `projectTypeKey` is used |
| `graphql-errors.json` | any | HTTP 200 with `errors` and `data: null` |
