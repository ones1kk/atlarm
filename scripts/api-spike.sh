#!/usr/bin/env bash
# Phase 0 API check script. Follows "Script specification" and "Check criteria" in
# docs/plan.md section 9.
#
# The token never ends up on screen, on disk, in process arguments or in the environment of
# child processes. Credentials reach curl as a config file on standard input (-K -).
# Raw responses are saved only under spike-output/<name>/ (ignored by git).
#
# Must run on the bash that ships with macOS (3.2). No associative arrays, ${var,,} or mapfile.

set -euo pipefail
set +x
umask 077

readonly GRAPHQL_URL="https://home.atlassian.com/gateway/api/graphql"
readonly JIRA_API_BASE="https://api.atlassian.com/ex/jira"
readonly WEB_NOTIFICATIONS_URL="https://home.atlassian.com/notifications"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
readonly SPIKE_ROOT="$REPO_ROOT/spike-output"

usage() {
    cat <<'EOF'
Usage: scripts/api-spike.sh [--scoped] [--out <name>] [--write]

Checks that the Atlassian notifications GraphQL API works with an API token and
saves the raw responses to spike-output/<name>/. Read-only by default.

Options:
  --scoped       Run with a scoped API token (check G2). Without it, an unscoped token (check G1)
  --out <name>   Output directory name. Results go to spike-output/<name>/.
                 Defaults to classic or scoped. "spike-output/<name>" is accepted too
  --write        Run the read -> unread round trip (check G4). Runs only after showing the
                 target notification and getting a y
  -h, --help     Show this help

Input (asked in the terminal when the environment variable is not set):
  ATL_USER       Atlassian account e-mail
  ATL_TOKEN      API token. Typing it in the terminal is recommended (input is hidden)
  ATL_HOST       Optional. Site host name (e.g. your-domain.atlassian.net). Used by steps 5, 6 and 8.
                 Set it to an empty value (ATL_HOST=) to skip without being asked

Exit status: 0 = no FAIL, 1 = at least one FAIL, 2 = usage error
EOF
}

die() {
    printf 'error: %s\n' "$1" >&2
    exit 1
}

die_usage() {
    printf 'error: %s\n\n' "$1" >&2
    usage >&2
    exit 2
}

# ---------------------------------------------------------------------------
# GraphQL documents, copied as is from docs/plan.md Appendix A.1 to A.2. Do not change fields or arguments.
# ---------------------------------------------------------------------------

q_me() {
    cat <<'EOF'
query Me {
  me {
    user {
      accountId
      name
      picture
    }
  }
}
EOF
}

q_my_notifications() {
    cat <<'EOF'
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
EOF
}

q_notifications_by_group_id() {
    cat <<'EOF'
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
EOF
}

q_cloud_ids_for_hostnames() {
    cat <<'EOF'
query RetrieveCloudIDsForHostnames($hostNames: [String!]!) {
  tenantContexts(hostNames: $hostNames) {
    cloudId
    hostName
  }
}
EOF
}

q_mark_as_read() {
    cat <<'EOF'
mutation MarkAsRead($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByIdsAsRead(
      ids: $notificationIDs
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}
EOF
}

q_mark_as_unread() {
    cat <<'EOF'
mutation MarkAsUnread($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
  notifications {
    markNotificationsByIdsAsUnread(
      ids: $notificationIDs
      collabContextRoutingAri: $collabContextRoutingAri
    )
  }
}
EOF
}

# ---------------------------------------------------------------------------
# Arguments and input
# ---------------------------------------------------------------------------

TOKEN_KIND=classic
OUT_NAME=""
WRITE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --scoped) TOKEN_KIND=scoped ;;
        --out)
            [ $# -ge 2 ] || die_usage "--out needs a name"
            OUT_NAME=$2
            shift
            ;;
        --out=*) OUT_NAME=${1#--out=} ;;
        --write) WRITE=1 ;;
        -h | --help)
            usage
            exit 0
            ;;
        *) die_usage "unknown argument: $1" ;;
    esac
    shift
done

OUT_NAME=${OUT_NAME:-$TOKEN_KIND}
OUT_NAME=${OUT_NAME#./}
OUT_NAME=${OUT_NAME#spike-output/}
OUT_NAME=${OUT_NAME%/}
out_name_re='^[A-Za-z0-9][A-Za-z0-9._-]*$'
if ! [[ $OUT_NAME =~ $out_name_re ]]; then
    die_usage "--out name may contain only letters, digits, . _ - and no subdirectories: $OUT_NAME"
fi
readonly OUT="$SPIKE_ROOT/$OUT_NAME"

for cmd in curl jq; do
    command -v "$cmd" >/dev/null 2>&1 || die "$cmd not found. Install it and run again"
done

if [ "$TOKEN_KIND" = scoped ]; then
    AUTH_GATE=G2
else
    AUTH_GATE=G1
fi

if [ -z "${ATL_USER:-}" ]; then
    [ -t 0 ] || die "ATL_USER is not set and there is no terminal to ask"
    IFS= read -r -p "Atlassian account e-mail: " ATL_USER
fi
if [ -z "${ATL_TOKEN:-}" ]; then
    [ -t 0 ] || die "ATL_TOKEN is not set and there is no terminal to ask"
    IFS= read -r -s -p "API token (${TOKEN_KIND}, input is hidden): " ATL_TOKEN
    printf '\n' >&2
fi
if [ -z "${ATL_HOST+set}" ] && [ -t 0 ]; then
    IFS= read -r -p "Site host name (optional, e.g. your-domain.atlassian.net; press Enter to skip): " ATL_HOST
fi
ATL_HOST=${ATL_HOST:-}

# Keep the token out of the environment of child processes (curl, jq).
export -n ATL_USER ATL_TOKEN ATL_HOST

# The values go inside a double-quoted string in the curl config, so reject quotes,
# backslashes and control characters.
unsafe_re='["\\[:cntrl:]]'
[ -n "$ATL_USER" ] || die "e-mail is empty"
[ -n "$ATL_TOKEN" ] || die "API token is empty"
if [[ $ATL_USER =~ $unsafe_re ]] || [[ $ATL_USER == *:* ]]; then
    die "e-mail contains a character that is not allowed (: \" \\ or a control character)"
fi
if [[ $ATL_TOKEN =~ $unsafe_re ]]; then
    die "API token contains a character that is not allowed (\" \\ or a control character). Check that it was copied correctly"
fi

if [ -n "$ATL_HOST" ]; then
    ATL_HOST=${ATL_HOST#http://}
    ATL_HOST=${ATL_HOST#https://}
    ATL_HOST=${ATL_HOST%%/*}
    ATL_HOST=$(printf '%s' "$ATL_HOST" | tr '[:upper:]' '[:lower:]')
    host_re='^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'
    [[ $ATL_HOST =~ $host_re ]] || die "not a site host name: $ATL_HOST"
fi

mkdir -p "$OUT"
# Remove only the files this script creates, so results from a previous run do not mix in.
find "$OUT" -maxdepth 1 -type f \( -name '*.json' -o -name '*.headers' -o -name '*.txt' -o -name '*.tsv' \) -delete
readonly STEPS="$OUT/steps.tsv"
: >"$STEPS"

# ---------------------------------------------------------------------------
# HTTP calls and result recording
# ---------------------------------------------------------------------------

auth_config() {
    printf 'user = "%s:%s"\n' "$ATL_USER" "$ATL_TOKEN"
}

LAST_HTTP=000
LAST_TIME=0

# request <name> <method> <URL> [request body file]
request() {
    local name=$1 method=$2 url=$3 body=${4:-}
    local json="$OUT/$name.json" headers="$OUT/$name.headers"
    local w="" rc=0
    local -a extra=()
    [ -z "$body" ] || extra=(--data-binary "@$body")
    : >"$json"
    : >"$headers"
    w=$(auth_config | curl -sS -K - --max-time 60 \
        -X "$method" "$url" \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -H 'Cache-Control: no-cache' \
        -D "$headers" -o "$json" \
        -w '%{http_code} %{time_total}' \
        ${extra[@]+"${extra[@]}"}) || rc=$?
    LAST_HTTP=${w%% *}
    LAST_TIME=${w##* }
    [ -n "$LAST_HTTP" ] || LAST_HTTP=000
    [ -n "$LAST_TIME" ] || LAST_TIME=0
    [ "$rc" -eq 0 ] || printf '  curl failed (exit %s)\n' "$rc" >&2
}

# errors state: no (none) | yes (present) | invalid (not JSON)
errors_state() {
    local f=$1
    if ! jq -e . "$f" >/dev/null 2>&1; then
        echo invalid
    elif jq -e '(.errors // []) | length > 0' "$f" >/dev/null 2>&1; then
        echo yes
    else
        echo no
    fi
}

errors_label() {
    case "$1" in
        no) echo "none" ;;
        yes) echo "present" ;;
        *) echo "not JSON" ;;
    esac
}

first_error_message() {
    jq -r '[.errors[]?.message // empty][0] // empty' "$1" 2>/dev/null | cut -c1-160
}

# record <step> <name>: append the last request result to steps.tsv and print a progress line.
record() {
    local step=$1 name=$2 state
    state=$(errors_state "$OUT/$name.json")
    printf '%s\t%s\t%s\t%s\t%s\n' "$step" "$name" "$LAST_HTTP" "$LAST_TIME" "$state" >>"$STEPS"
    printf '[%-3s] %-34s HTTP %s  %6ss  errors: %s\n' "$step" "$name" "$LAST_HTTP" "$LAST_TIME" "$(errors_label "$state")"
    if [ "$state" = yes ]; then
        printf '      first error: %s\n' "$(first_error_message "$OUT/$name.json")"
    fi
}

# graphql <step> <name> <URL> <document> <variables JSON>
graphql() {
    local step=$1 name=$2 url=$3 query=$4 vars=$5
    local req="$OUT/$name.request.json"
    jq -n --arg q "$query" --argjson v "$vars" '{query: $q, variables: $v}' >"$req"
    request "$name" POST "$url" "$req"
    record "$step" "$name"
}

# rest_get <step> <name> <URL>
rest_get() {
    request "$2" GET "$3"
    record "$1" "$2"
}

step_field() {
    awk -F'\t' -v n="$1" -v c="$2" '$2 == n { v = $c } END { print v }' "$STEPS"
}

step_ran() {
    [ -n "$(step_field "$1" 2)" ]
}

step_ok() {
    [ "$(step_field "$1" 3)" = 200 ] && [ "$(step_field "$1" 5)" = no ]
}

step_brief() {
    if ! step_ran "$1"; then
        echo "$1: not run"
    else
        echo "$1: HTTP $(step_field "$1" 3), errors $(errors_label "$(step_field "$1" 5)")"
    fi
}

latest_timestamp() {
    jq -r '[.data.notifications.notificationFeed.nodes[]?.headNotification.timestamp // empty] | max // empty' "$1" 2>/dev/null || true
}

node_count() {
    jq -r '[.data.notifications.notificationFeed.nodes[]?] | length' "$1" 2>/dev/null || echo 0
}

ts_epoch() {
    jq -rn --arg t "$1" '$t | try (sub("\\.[0-9]+"; "") | fromdateiso8601 | tostring) catch empty'
}

ts_local() {
    jq -rn --arg t "$1" '$t | try (sub("\\.[0-9]+"; "") | fromdateiso8601 | strflocaltime("%Y-%m-%d %H:%M:%S %Z")) catch "cannot convert to local time"'
}

ts_describe() {
    if [ -z "$1" ]; then
        echo "none"
    else
        echo "$1 (local $(ts_local "$1"))"
    fi
}

# ---------------------------------------------------------------------------
# Steps 1 to 8: read-only
# ---------------------------------------------------------------------------

Q_MY_NOTIFICATIONS=$(q_my_notifications)
VARS_UNREAD='{"first":5,"flat":false,"readState":"unread"}'
VARS_ALL='{"first":5,"flat":false,"readState":null}'
CLOUD_ID=""

printf 'Token kind: %s, output: %s\n\n' "$TOKEN_KIND" "${OUT#"$REPO_ROOT"/}"

graphql 1 me "$GRAPHQL_URL" "$(q_me)" '{}'
graphql 2 notifications-unread "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_UNREAD"
graphql 3 notifications-all "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_ALL"

graphql 4a notifications-flat-page1 "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" '{"first":100,"flat":true,"readState":null}'
cursor=$(jq -r '.data.notifications.notificationFeed.pageInfo.endCursor // empty' "$OUT/notifications-flat-page1.json" 2>/dev/null || true)
if [ -n "$cursor" ]; then
    graphql 4b notifications-flat-page2 "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" \
        "$(jq -nc --arg after "$cursor" '{first: 100, flat: true, readState: null, after: $after}')"
else
    printf '[4b ] skipped: page 1 has no endCursor\n'
fi

if [ -n "$ATL_HOST" ]; then
    graphql 5a cloud-ids "$GRAPHQL_URL" "$(q_cloud_ids_for_hostnames)" "$(jq -nc --arg h "$ATL_HOST" '{hostNames: [$h]}')"
    CLOUD_ID=$(jq -r --arg h "$ATL_HOST" '
        [.data.tenantContexts[]? | select(. != null and .cloudId != null)] as $all
        | ([$all[] | select((.hostName // "") | ascii_downcase == $h)] + $all)[0].cloudId // empty
    ' "$OUT/cloud-ids.json" 2>/dev/null || true)
    cloud_re='^[A-Za-z0-9-]+$'
    if [ -n "$CLOUD_ID" ] && ! [[ $CLOUD_ID =~ $cloud_re ]]; then
        printf '      cloudId has an unexpected format; not used\n'
        CLOUD_ID=""
    fi
    if [ -n "$CLOUD_ID" ]; then
        graphql 5b notifications-all-routed "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" \
            "$(jq -nc --arg ari "ari:cloud:platform::site/$CLOUD_ID" '{first: 5, flat: false, readState: null, collabContextRoutingAri: $ari}')"
    else
        printf '[5b ] skipped: no cloudId for the host name\n'
    fi
    # This call sends credentials, so send it only to an Atlassian Cloud site domain.
    if [[ $ATL_HOST == *.atlassian.net ]]; then
        graphql 6 notifications-all-site-endpoint "https://$ATL_HOST/gateway/api/graphql" "$Q_MY_NOTIFICATIONS" "$VARS_ALL"
    else
        printf '[6  ] skipped: ATL_HOST is not *.atlassian.net, so credentials are not sent\n'
    fi
else
    printf '[5  ] skipped: no ATL_HOST\n[6  ] skipped: no ATL_HOST\n'
fi

group_line=$(jq -r '[.data.notifications.notificationFeed.nodes[]? | select((.groupSize // 0) > 1)][0] // empty | [.groupId, (.groupSize | tostring)] | @tsv' "$OUT/notifications-all.json" 2>/dev/null || true)
if [ -n "$group_line" ]; then
    group_id=${group_line%%$'\t'*}
    group_size=${group_line##*$'\t'}
    graphql 7 group "$GRAPHQL_URL" "$(q_notifications_by_group_id)" \
        "$(jq -nc --arg g "$group_id" --argjson n "$group_size" '{groupId: $g, first: $n, readState: null}')"
else
    printf '[7  ] skipped: no notification with groupSize > 1 in the step 3 response\n'
fi

jira_line=$(jq -r '
    [.data.notifications.notificationFeed.nodes[]?.headNotification
     | select(any(.analyticsAttributes[]?; .key == "registrationProduct" and ((.value // "") | ascii_downcase) == "jira"))
     | select((.content.path // []) | length > 0)
     | .content.path[0]][0] // empty
    | [(.url // ""), (.title // "")] | @tsv
' "$OUT/notifications-all.json" 2>/dev/null || true)
if [ -z "$jira_line" ]; then
    printf '[8  ] skipped: no Jira notification with a path in the step 3 response\n'
elif [ -z "$CLOUD_ID" ]; then
    printf '[8  ] skipped: no cloudId (ATL_HOST is required)\n'
else
    jira_url=${jira_line%%$'\t'*}
    jira_title=${jira_line#*$'\t'}
    jira_host=""
    url_host_re='^https?://([^/:]+)'
    if [[ $jira_url =~ $url_host_re ]]; then
        jira_host=$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')
    fi
    project_key=${jira_title%%-*}
    key_re='^[A-Za-z0-9_]+$'
    if [ "$jira_host" != "$ATL_HOST" ]; then
        printf '[8  ] skipped: the Jira notification is from a site other than ATL_HOST\n'
    elif ! [[ $project_key =~ $key_re ]]; then
        printf '[8  ] skipped: no project key in path[0].title\n'
    else
        rest_get 8 jira-project "$JIRA_API_BASE/$CLOUD_ID/rest/api/3/project/$project_key"
    fi
fi

# ---------------------------------------------------------------------------
# Step 9: only with --write. Read -> unread round trip
# ---------------------------------------------------------------------------

G4_STATUS=SKIP
G4_REASON="run without --write"
MARK_PENDING=0

on_interrupt() {
    if [ "$MARK_PENDING" -eq 1 ]; then
        printf '\nwarning: interrupted before the notification marked as read was restored. Mark it as unread at %s.\n' "$WEB_NOTIFICATIONS_URL" >&2
    fi
    exit 130
}
trap on_interrupt INT TERM

contains_id() {
    jq -e --arg id "$2" 'any(.data.notifications.notificationFeed.nodes[]?; .headNotification.notificationId == $id)' "$1" >/dev/null 2>&1
}

# recheck <step> <name> <notification id> <present|absent>: the change may take a moment to show,
# so check up to 3 times, 2 seconds apart.
recheck() {
    local step=$1 name=$2 id=$3 want=$4 i
    for i in 1 2 3; do
        sleep 2
        graphql "$step" "$name" "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_UNREAD"
        if step_ok "$name"; then
            if [ "$want" = absent ] && ! contains_id "$OUT/$name.json" "$id"; then return 0; fi
            if [ "$want" = present ] && contains_id "$OUT/$name.json" "$id"; then return 0; fi
        fi
        [ "$i" -eq 3 ] || printf '      not in the expected state yet; checking again\n'
    done
    return 1
}

run_write_check() {
    local line id msg ans="" ids_vars read_ok=0 read_seen=0 unread_ok=0 unread_seen=0
    if ! step_ok me || ! step_ok notifications-unread; then
        G4_STATUS=SKIP
        G4_REASON="not run because steps 1 and 2 did not succeed"
        return
    fi
    # Changing only the head of a grouped notification may leave the group in the list, so prefer
# a notification that is not grouped.
    line=$(jq -r '
        [.data.notifications.notificationFeed.nodes[]?] as $n
        | ([$n[] | select((.groupSize // 1) <= 1)] + $n)[0] // empty
        | [.headNotification.notificationId, (.headNotification.content.message // "")] | @tsv
    ' "$OUT/notifications-unread.json" 2>/dev/null || true)
    if [ -z "$line" ]; then
        G4_STATUS=SKIP
        G4_REASON="no unread notification. Create one and run again"
        return
    fi
    id=${line%%$'\t'*}
    msg=${line#*$'\t'}

    printf '\n[9  ] Notification for the read -> unread round trip\n      message: %s\n' "$msg"
    printf '      This briefly marks the notification as read and then as unread again. Type y to continue: '
    { IFS= read -r ans </dev/tty; } 2>/dev/null || ans=""
    if [ "$ans" != y ]; then
        printf '\n'
        G4_STATUS=SKIP
        G4_REASON="not run because the confirmation was not y"
        return
    fi

    ids_vars=$(jq -nc --arg id "$id" '{notificationIDs: [$id]}')
    MARK_PENDING=1
    graphql 9a mark-as-read "$GRAPHQL_URL" "$(q_mark_as_read)" "$ids_vars"
    step_ok mark-as-read && read_ok=1
    if [ "$read_ok" -eq 1 ] && recheck 9b mark-recheck-after-read "$id" absent; then
        read_seen=1
    fi
    # Restore the original state (unread) whatever the result of marking it as read.
    graphql 9c mark-as-unread "$GRAPHQL_URL" "$(q_mark_as_unread)" "$ids_vars"
    if step_ok mark-as-unread; then
        unread_ok=1
        MARK_PENDING=0
        if recheck 9d mark-recheck-after-unread "$id" present; then
            unread_seen=1
        fi
    else
        printf '\nwarning: could not mark it as unread again. Mark the notification above as unread at %s.\n' "$WEB_NOTIFICATIONS_URL" >&2
    fi

    if [ "$read_ok" -eq 1 ] && [ "$read_seen" -eq 1 ] && [ "$unread_ok" -eq 1 ] && [ "$unread_seen" -eq 1 ]; then
        G4_STATUS=PASS
        G4_REASON="both mutations HTTP 200 with no errors; the notification left and came back on refetch"
    else
        G4_STATUS=FAIL
        G4_REASON="$(step_brief mark-as-read); gone on refetch=$read_seen; $(step_brief mark-as-unread); back on refetch=$unread_seen"
    fi
}

if [ "$WRITE" -eq 1 ]; then
    run_write_check
fi

# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------

# G1 / G2: steps 1 to 3 return HTTP 200, no errors, and data.me.user.accountId is present.
AUTH_STATUS=FAIL
if step_ok me && step_ok notifications-unread && step_ok notifications-all \
    && jq -e '.data.me.user.accountId | type == "string" and length > 0' "$OUT/me.json" >/dev/null 2>&1; then
    AUTH_STATUS=PASS
    AUTH_REASON="steps 1 to 3 all HTTP 200, no errors, accountId present"
else
    AUTH_REASON="$(step_brief me); $(step_brief notifications-unread); $(step_brief notifications-all)"
    if step_ok me && ! jq -e '.data.me.user.accountId' "$OUT/me.json" >/dev/null 2>&1; then
        AUTH_REASON="$AUTH_REASON; no accountId"
    fi
fi

# G3: does the latest timestamp of step 3 match the latest notification on the web?
# A person compares with the web view.
TS3=$(latest_timestamp "$OUT/notifications-all.json")
TS5=""
step_ran notifications-all-routed && TS5=$(latest_timestamp "$OUT/notifications-all-routed.json")
G3_STATUS=MANUAL
G3_REASON="compare the step 3 latest, $(ts_describe "$TS3"), with the latest notification at $WEB_NOTIFICATIONS_URL"
if [ -z "$TS3" ] && [ -n "$TS5" ]; then
    # The unscoped fetch is empty but the routed one is not: this tenant needs routing.
    G3_STATUS=FAIL
    G3_REASON="step 3 (unscoped) returned no notifications but step 5 (with collabContextRoutingAri) did, latest $(ts_describe "$TS5") -> this tenant only answers routed calls"
elif [ -z "$TS3" ]; then
    G3_STATUS=SKIP
    G3_REASON="nothing to compare: neither step 3 nor step 5 returned notifications"
elif [ -n "$TS5" ]; then
    e3=$(ts_epoch "$TS3")
    e5=$(ts_epoch "$TS5")
    if [ -n "$e3" ] && [ -n "$e5" ] && [ "$e5" -gt "$e3" ]; then
        G3_STATUS=FAIL
        G3_REASON="step 5 (with collabContextRoutingAri) is newer than step 3 -> this tenant only answers routed calls"
    fi
fi
if [ "$G3_STATUS" = MANUAL ] && [ -t 0 ]; then
    latest_msg=$(jq -r '[.data.notifications.notificationFeed.nodes[]?.headNotification] | max_by(.timestamp) | .content.message // empty' "$OUT/notifications-all.json" 2>/dev/null || true)
    printf '\nG3 check: latest notification from step 3 (unscoped fetch)\n      time: %s\n      message: %s\n' "$(ts_describe "$TS3")" "$latest_msg"
    printf '      Is it the same as the latest notification at %s? [y/n, Enter = decide later]: ' "$WEB_NOTIFICATIONS_URL"
    g3_ans=""
    IFS= read -r g3_ans || g3_ans=""
    case "$g3_ans" in
        y | Y)
            G3_STATUS=PASS
            G3_REASON="step 3 latest notification matches the web (confirmed by the user)"
            ;;
        n | N)
            G3_STATUS=FAIL
            if [ -n "$TS5" ]; then
                G3_REASON="step 3 is older than the web. If the step 5 latest, $(ts_describe "$TS5"), also differs from the web, stop and report"
            else
                G3_REASON="step 3 is older than the web. Set ATL_HOST and check the step 5 result"
            fi
            ;;
    esac
fi

# G5: response headers, message language and content.type values were recorded.
feed_files=()
for f in notifications-unread notifications-all notifications-flat-page1 notifications-flat-page2 notifications-all-routed notifications-all-site-endpoint; do
    if [ -s "$OUT/$f.json" ]; then
        feed_files+=("$OUT/$f.json")
    fi
done
collect() {
    [ ${#feed_files[@]} -gt 0 ] || return 0
    jq -r ".data.notifications.notificationFeed.nodes[]?.headNotification | $1" "${feed_files[@]}" 2>/dev/null || true
}
collect '.content.type // empty' | sort | uniq -c | sort -rn >"$OUT/content-types.txt"
collect '.analyticsAttributes[]? | .key // empty' | sort | uniq -c | sort -rn >"$OUT/analytics-keys.txt"
collect '(.analyticsAttributes // []) as $a
    | "registrationProduct=\([$a[] | select(.key == "registrationProduct") | .value][0] // "-") subProduct=\([$a[] | select(.key == "subProduct") | .value][0] // "-")"' \
    | sort | uniq -c | sort -rn >"$OUT/products.txt"
collect '.content.message // empty' | sort -u >"$OUT/messages.txt"
find "$OUT" -maxdepth 1 -type f -name '*.headers' -exec cat {} + 2>/dev/null \
    | awk -F: '/^[A-Za-z0-9-]+:/ { print tolower($1) }' | sort | uniq -c | sort -rn >"$OUT/header-names.txt"

message_total=$(wc -l <"$OUT/messages.txt" | tr -d ' ')
message_non_ascii=$(LC_ALL=C grep -c '[^[:print:][:space:]]' "$OUT/messages.txt" || true)
message_english=$(grep -c -E ' mentioned | replied | reacted.+to your ' "$OUT/messages.txt" || true)
type_count=$(wc -l <"$OUT/content-types.txt" | tr -d ' ')
limit_headers=$(awk '{ print $2 }' "$OUT/header-names.txt" | grep -E 'rate|limit|retry|cost|quota' | paste -sd ',' - || true)
if [ -s "$OUT/notifications-all.headers" ] && [ "$message_total" -gt 0 ]; then
    G5_STATUS=PASS
    G5_REASON="${type_count} content.type values, ${message_total} messages (${message_non_ascii} with non-ASCII, ${message_english} matching the English engagement patterns), rate limit headers: ${limit_headers:-none}"
else
    G5_STATUS=FAIL
    G5_REASON="no response headers or notification messages collected (0 notifications or the fetch failed)"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

print_summary() {
    local step name http time state g1s g1r g2s g2r
    printf '\n== Results by step ==\n'
    printf '%-4s %-34s %-5s %-9s %s\n' step name HTTP time errors
    while IFS=$'\t' read -r step name http time state; do
        printf '%-4s %-34s %-5s %-9s %s\n' "$step" "$name" "$http" "${time}s" "$(errors_label "$state")"
    done <"$STEPS"

    printf '\n== Notification times ==\n'
    printf 'Step 3 notifications-all latest:        %s\n' "$(ts_describe "$TS3")"
    if step_ran notifications-all-routed; then
        printf 'Step 5 notifications-all-routed latest: %s\n' "$(ts_describe "$TS5")"
    else
        printf 'Step 5 notifications-all-routed latest: not run\n'
    fi
    if step_ran notifications-all-site-endpoint; then
        printf 'Step 6 site endpoint latest:            %s\n' "$(ts_describe "$(latest_timestamp "$OUT/notifications-all-site-endpoint.json")")"
    fi
    printf 'Step 4 pagination: page 1 %s items' "$(node_count "$OUT/notifications-flat-page1.json")"
    if step_ran notifications-flat-page2; then
        printf ', page 2 %s items, page 2 hasNextPage=%s\n' "$(node_count "$OUT/notifications-flat-page2.json")" \
            "$(jq -r '.data.notifications.notificationFeed.pageInfo.hasNextPage // "-"' "$OUT/notifications-flat-page2.json" 2>/dev/null || echo -)"
    else
        printf ', page 2 not run\n'
    fi

    if [ "$AUTH_GATE" = G1 ]; then
        g1s=$AUTH_STATUS g1r=$AUTH_REASON
        g2s=SKIP g2r="run with an unscoped token. Checked by a --scoped run with a scoped token"
    else
        g1s=SKIP g1r="run with a scoped token. Checked by a run without --scoped"
        g2s=$AUTH_STATUS g2r=$AUTH_REASON
    fi
    printf '\n== Checks (docs/plan.md section 9) ==\n'
    printf '%-3s %-6s %s\n' G1 "$g1s" "$g1r"
    printf '%-3s %-6s %s\n' G2 "$g2s" "$g2r"
    printf '%-3s %-6s %s\n' G3 "$G3_STATUS" "$G3_REASON"
    printf '%-3s %-6s %s\n' G4 "$G4_STATUS" "$G4_REASON"
    printf '%-3s %-6s %s\n' G5 "$G5_STATUS" "$G5_REASON"
    printf '\nRaw output: %s/ (including content-types.txt, analytics-keys.txt, products.txt, messages.txt, header-names.txt)\n' "${OUT#"$REPO_ROOT"/}"
}

print_summary | tee "$OUT/summary.txt"

for s in "$AUTH_STATUS" "$G3_STATUS" "$G4_STATUS" "$G5_STATUS"; do
    [ "$s" != FAIL ] || exit 1
done
exit 0
