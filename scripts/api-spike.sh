#!/usr/bin/env bash
# Phase 0 API 확인 스크립트. 명세와 판정 기준은 docs/plan.md 9장 "스크립트 명세", "판정 기준"을 따른다.
#
# 토큰은 화면, 디스크, 프로세스 인자, 자식 프로세스 환경 어디에도 남기지 않는다.
# curl에는 설정 파일을 표준 입력(-K -)으로 넘겨 인증 정보를 전달한다.
# 응답 원본은 spike-output/<이름>/ 아래에만 저장한다(.gitignore 대상).
#
# macOS 기본 bash(3.2)에서 동작해야 한다. 연관 배열, ${var,,}, mapfile을 쓰지 않는다.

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
사용법: scripts/api-spike.sh [--scoped] [--out <이름>] [--write]

Atlassian notifications GraphQL API가 API token으로 동작하는지 확인하고
응답 원본을 spike-output/<이름>/ 에 저장한다. 기본은 읽기 전용이다.

옵션:
  --scoped       scope 있는 API token으로 실행한다(판정 G2). 생략하면 scope 없는 토큰(판정 G1)
  --out <이름>   저장 디렉터리 이름. spike-output/<이름>/ 에 저장한다.
                 기본값은 classic 또는 scoped. "spike-output/<이름>" 형태도 받는다
  --write        읽음 → 읽지 않음 왕복을 실행한다(판정 G4). 대상 알림을 보여 주고 y 입력을 받은 뒤에만 실행한다
  -h, --help     이 도움말

입력(환경 변수가 없으면 터미널에서 묻는다):
  ATL_USER       Atlassian 계정 이메일
  ATL_TOKEN      API token. 터미널 입력을 권장한다(입력 내용은 표시되지 않음)
  ATL_HOST       선택. 사이트 호스트명(예: your-domain.atlassian.net). 5·6·8번 단계에 쓴다.
                 빈 값으로 지정하면(ATL_HOST=) 묻지 않고 건너뛴다

종료 코드: 0 = FAIL 판정 없음, 1 = FAIL 판정 있음, 2 = 사용법 오류
EOF
}

die() {
    printf '오류: %s\n' "$1" >&2
    exit 1
}

die_usage() {
    printf '오류: %s\n\n' "$1" >&2
    usage >&2
    exit 2
}

# ---------------------------------------------------------------------------
# GraphQL 문서. docs/plan.md 부록 A.1~A.2의 문자열을 그대로 옮긴 것이다. 필드와 인자를 바꾸지 않는다.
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
# 인자와 입력
# ---------------------------------------------------------------------------

TOKEN_KIND=classic
OUT_NAME=""
WRITE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --scoped) TOKEN_KIND=scoped ;;
        --out)
            [ $# -ge 2 ] || die_usage "--out 뒤에 이름이 필요합니다"
            OUT_NAME=$2
            shift
            ;;
        --out=*) OUT_NAME=${1#--out=} ;;
        --write) WRITE=1 ;;
        -h | --help)
            usage
            exit 0
            ;;
        *) die_usage "알 수 없는 인자: $1" ;;
    esac
    shift
done

OUT_NAME=${OUT_NAME:-$TOKEN_KIND}
OUT_NAME=${OUT_NAME#./}
OUT_NAME=${OUT_NAME#spike-output/}
OUT_NAME=${OUT_NAME%/}
out_name_re='^[A-Za-z0-9][A-Za-z0-9._-]*$'
if ! [[ $OUT_NAME =~ $out_name_re ]]; then
    die_usage "--out 이름은 영문·숫자·. _ - 만 쓸 수 있고 하위 디렉터리를 둘 수 없습니다: $OUT_NAME"
fi
readonly OUT="$SPIKE_ROOT/$OUT_NAME"

for cmd in curl jq; do
    command -v "$cmd" >/dev/null 2>&1 || die "$cmd 가 없습니다. 설치 후 다시 실행하세요"
done

if [ "$TOKEN_KIND" = scoped ]; then
    AUTH_GATE=G2
else
    AUTH_GATE=G1
fi

if [ -z "${ATL_USER:-}" ]; then
    [ -t 0 ] || die "ATL_USER가 없고 입력을 받을 터미널도 없습니다"
    IFS= read -r -p "Atlassian 계정 이메일: " ATL_USER
fi
if [ -z "${ATL_TOKEN:-}" ]; then
    [ -t 0 ] || die "ATL_TOKEN이 없고 입력을 받을 터미널도 없습니다"
    IFS= read -r -s -p "API token(${TOKEN_KIND}, 입력 내용은 표시되지 않음): " ATL_TOKEN
    printf '\n' >&2
fi
if [ -z "${ATL_HOST+set}" ] && [ -t 0 ]; then
    IFS= read -r -p "사이트 호스트명(선택. 예: your-domain.atlassian.net, 없으면 엔터): " ATL_HOST
fi
ATL_HOST=${ATL_HOST:-}

# 자식 프로세스(curl, jq)의 환경에 토큰이 들어가지 않게 한다.
export -n ATL_USER ATL_TOKEN ATL_HOST

# curl 설정 파일의 큰따옴표 문자열 안에 넣으므로 따옴표·역슬래시·제어 문자를 막는다.
unsafe_re='["\\[:cntrl:]]'
[ -n "$ATL_USER" ] || die "이메일이 비어 있습니다"
[ -n "$ATL_TOKEN" ] || die "API token이 비어 있습니다"
if [[ $ATL_USER =~ $unsafe_re ]] || [[ $ATL_USER == *:* ]]; then
    die "이메일에 쓸 수 없는 문자(: \" \\ 제어 문자)가 있습니다"
fi
if [[ $ATL_TOKEN =~ $unsafe_re ]]; then
    die "API token에 쓸 수 없는 문자(\" \\ 제어 문자)가 있습니다. 복사가 잘못되지 않았는지 확인하세요"
fi

if [ -n "$ATL_HOST" ]; then
    ATL_HOST=${ATL_HOST#http://}
    ATL_HOST=${ATL_HOST#https://}
    ATL_HOST=${ATL_HOST%%/*}
    ATL_HOST=$(printf '%s' "$ATL_HOST" | tr '[:upper:]' '[:lower:]')
    host_re='^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'
    [[ $ATL_HOST =~ $host_re ]] || die "사이트 호스트명 형식이 아닙니다: $ATL_HOST"
fi

mkdir -p "$OUT"
# 이전 실행의 결과가 섞이지 않게 이 스크립트가 만드는 파일만 지운다.
find "$OUT" -maxdepth 1 -type f \( -name '*.json' -o -name '*.headers' -o -name '*.txt' -o -name '*.tsv' \) -delete
readonly STEPS="$OUT/steps.tsv"
: >"$STEPS"

# ---------------------------------------------------------------------------
# HTTP 호출과 결과 기록
# ---------------------------------------------------------------------------

auth_config() {
    printf 'user = "%s:%s"\n' "$ATL_USER" "$ATL_TOKEN"
}

LAST_HTTP=000
LAST_TIME=0

# request <이름> <메서드> <URL> [요청 본문 파일]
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
    [ "$rc" -eq 0 ] || printf '  curl 실패(exit %s)\n' "$rc" >&2
}

# errors 상태: no(없음) | yes(있음) | invalid(JSON 아님)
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
        no) echo "없음" ;;
        yes) echo "있음" ;;
        *) echo "JSON 아님" ;;
    esac
}

first_error_message() {
    jq -r '[.errors[]?.message // empty][0] // empty' "$1" 2>/dev/null | cut -c1-160
}

# record <단계> <이름>: 직전 request 결과를 steps.tsv에 적고 진행 줄을 출력한다.
record() {
    local step=$1 name=$2 state
    state=$(errors_state "$OUT/$name.json")
    printf '%s\t%s\t%s\t%s\t%s\n' "$step" "$name" "$LAST_HTTP" "$LAST_TIME" "$state" >>"$STEPS"
    printf '[%-3s] %-34s HTTP %s  %6ss  errors: %s\n' "$step" "$name" "$LAST_HTTP" "$LAST_TIME" "$(errors_label "$state")"
    if [ "$state" = yes ]; then
        printf '      첫 오류: %s\n' "$(first_error_message "$OUT/$name.json")"
    fi
}

# graphql <단계> <이름> <URL> <문서> <variables JSON>
graphql() {
    local step=$1 name=$2 url=$3 query=$4 vars=$5
    local req="$OUT/$name.request.json"
    jq -n --arg q "$query" --argjson v "$vars" '{query: $q, variables: $v}' >"$req"
    request "$name" POST "$url" "$req"
    record "$step" "$name"
}

# rest_get <단계> <이름> <URL>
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
        echo "$1: 실행 안 됨"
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
    jq -rn --arg t "$1" '$t | try (sub("\\.[0-9]+"; "") | fromdateiso8601 | strflocaltime("%Y-%m-%d %H:%M:%S %Z")) catch "로컬 시각 변환 불가"'
}

ts_describe() {
    if [ -z "$1" ]; then
        echo "없음"
    else
        echo "$1 (로컬 $(ts_local "$1"))"
    fi
}

# ---------------------------------------------------------------------------
# 단계 1~8: 읽기 전용
# ---------------------------------------------------------------------------

Q_MY_NOTIFICATIONS=$(q_my_notifications)
VARS_UNREAD='{"first":5,"flat":false,"readState":"unread"}'
VARS_ALL='{"first":5,"flat":false,"readState":null}'
CLOUD_ID=""

printf '토큰 종류: %s, 저장 위치: %s\n\n' "$TOKEN_KIND" "${OUT#"$REPO_ROOT"/}"

graphql 1 me "$GRAPHQL_URL" "$(q_me)" '{}'
graphql 2 notifications-unread "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_UNREAD"
graphql 3 notifications-all "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_ALL"

graphql 4a notifications-flat-page1 "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" '{"first":100,"flat":true,"readState":null}'
cursor=$(jq -r '.data.notifications.notificationFeed.pageInfo.endCursor // empty' "$OUT/notifications-flat-page1.json" 2>/dev/null || true)
if [ -n "$cursor" ]; then
    graphql 4b notifications-flat-page2 "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" \
        "$(jq -nc --arg after "$cursor" '{first: 100, flat: true, readState: null, after: $after}')"
else
    printf '[4b ] 건너뜀: 1페이지에 endCursor가 없음\n'
fi

if [ -n "$ATL_HOST" ]; then
    graphql 5a cloud-ids "$GRAPHQL_URL" "$(q_cloud_ids_for_hostnames)" "$(jq -nc --arg h "$ATL_HOST" '{hostNames: [$h]}')"
    CLOUD_ID=$(jq -r --arg h "$ATL_HOST" '
        [.data.tenantContexts[]? | select(. != null and .cloudId != null)] as $all
        | ([$all[] | select((.hostName // "") | ascii_downcase == $h)] + $all)[0].cloudId // empty
    ' "$OUT/cloud-ids.json" 2>/dev/null || true)
    cloud_re='^[A-Za-z0-9-]+$'
    if [ -n "$CLOUD_ID" ] && ! [[ $CLOUD_ID =~ $cloud_re ]]; then
        printf '      cloudId 형식이 예상과 달라 쓰지 않음\n'
        CLOUD_ID=""
    fi
    if [ -n "$CLOUD_ID" ]; then
        graphql 5b notifications-all-routed "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" \
            "$(jq -nc --arg ari "ari:cloud:platform::site/$CLOUD_ID" '{first: 5, flat: false, readState: null, collabContextRoutingAri: $ari}')"
    else
        printf '[5b ] 건너뜀: 호스트명으로 cloudId를 얻지 못함\n'
    fi
    # 인증 정보를 보내는 호출이므로 Atlassian Cloud 사이트 도메인일 때만 보낸다.
    if [[ $ATL_HOST == *.atlassian.net ]]; then
        graphql 6 notifications-all-site-endpoint "https://$ATL_HOST/gateway/api/graphql" "$Q_MY_NOTIFICATIONS" "$VARS_ALL"
    else
        printf '[6  ] 건너뜀: ATL_HOST가 *.atlassian.net이 아니라 인증 정보를 보내지 않음\n'
    fi
else
    printf '[5  ] 건너뜀: ATL_HOST 없음\n[6  ] 건너뜀: ATL_HOST 없음\n'
fi

group_line=$(jq -r '[.data.notifications.notificationFeed.nodes[]? | select((.groupSize // 0) > 1)][0] // empty | [.groupId, (.groupSize | tostring)] | @tsv' "$OUT/notifications-all.json" 2>/dev/null || true)
if [ -n "$group_line" ]; then
    group_id=${group_line%%$'\t'*}
    group_size=${group_line##*$'\t'}
    graphql 7 group "$GRAPHQL_URL" "$(q_notifications_by_group_id)" \
        "$(jq -nc --arg g "$group_id" --argjson n "$group_size" '{groupId: $g, first: $n, readState: null}')"
else
    printf '[7  ] 건너뜀: 3번 응답에 groupSize > 1인 알림이 없음\n'
fi

jira_line=$(jq -r '
    [.data.notifications.notificationFeed.nodes[]?.headNotification
     | select(any(.analyticsAttributes[]?; .key == "registrationProduct" and ((.value // "") | ascii_downcase) == "jira"))
     | select((.content.path // []) | length > 0)
     | .content.path[0]][0] // empty
    | [(.url // ""), (.title // "")] | @tsv
' "$OUT/notifications-all.json" 2>/dev/null || true)
if [ -z "$jira_line" ]; then
    printf '[8  ] 건너뜀: 3번 응답에 path가 있는 Jira 알림이 없음\n'
elif [ -z "$CLOUD_ID" ]; then
    printf '[8  ] 건너뜀: cloudId 없음(ATL_HOST를 지정해야 함)\n'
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
        printf '[8  ] 건너뜀: Jira 알림의 사이트가 ATL_HOST와 다름\n'
    elif ! [[ $project_key =~ $key_re ]]; then
        printf '[8  ] 건너뜀: path[0].title에서 프로젝트 키를 얻지 못함\n'
    else
        rest_get 8 jira-project "$JIRA_API_BASE/$CLOUD_ID/rest/api/3/project/$project_key"
    fi
fi

# ---------------------------------------------------------------------------
# 단계 9: --write일 때만. 읽음 → 읽지 않음 왕복
# ---------------------------------------------------------------------------

G4_STATUS=SKIP
G4_REASON="--write 없이 실행"
MARK_PENDING=0

on_interrupt() {
    if [ "$MARK_PENDING" -eq 1 ]; then
        printf '\n경고: 읽음 처리한 알림을 되돌리기 전에 중단됐습니다. %s 에서 그 알림을 읽지 않음으로 바꾸세요.\n' "$WEB_NOTIFICATIONS_URL" >&2
    fi
    exit 130
}
trap on_interrupt INT TERM

contains_id() {
    jq -e --arg id "$2" 'any(.data.notifications.notificationFeed.nodes[]?; .headNotification.notificationId == $id)' "$1" >/dev/null 2>&1
}

# recheck <단계> <이름> <알림 id> <present|absent>: 반영이 늦을 수 있어 2초 간격으로 3번까지 확인한다.
recheck() {
    local step=$1 name=$2 id=$3 want=$4 i
    for i in 1 2 3; do
        sleep 2
        graphql "$step" "$name" "$GRAPHQL_URL" "$Q_MY_NOTIFICATIONS" "$VARS_UNREAD"
        if step_ok "$name"; then
            if [ "$want" = absent ] && ! contains_id "$OUT/$name.json" "$id"; then return 0; fi
            if [ "$want" = present ] && contains_id "$OUT/$name.json" "$id"; then return 0; fi
        fi
        [ "$i" -eq 3 ] || printf '      기대한 상태가 아직 아님. 다시 확인\n'
    done
    return 1
}

run_write_check() {
    local line id msg ans="" ids_vars read_ok=0 read_seen=0 unread_ok=0 unread_seen=0
    if ! step_ok me || ! step_ok notifications-unread; then
        G4_STATUS=SKIP
        G4_REASON="1·2번이 성공하지 않아 실행하지 않음"
        return
    fi
    # 그룹 알림은 대표 알림 하나만 바꿔도 그룹이 목록에 남을 수 있어 그룹이 아닌 알림을 먼저 고른다.
    line=$(jq -r '
        [.data.notifications.notificationFeed.nodes[]?] as $n
        | ([$n[] | select((.groupSize // 1) <= 1)] + $n)[0] // empty
        | [.headNotification.notificationId, (.headNotification.content.message // "")] | @tsv
    ' "$OUT/notifications-unread.json" 2>/dev/null || true)
    if [ -z "$line" ]; then
        G4_STATUS=SKIP
        G4_REASON="읽지 않은 알림이 없음. 하나 만든 뒤 다시 실행"
        return
    fi
    id=${line%%$'\t'*}
    msg=${line#*$'\t'}

    printf '\n[9  ] 읽음 → 읽지 않음 왕복 대상 알림\n      message: %s\n' "$msg"
    printf '      이 알림을 잠깐 읽음으로 바꿨다가 다시 읽지 않음으로 돌립니다. 계속하려면 y 입력: '
    { IFS= read -r ans </dev/tty; } 2>/dev/null || ans=""
    if [ "$ans" != y ]; then
        printf '\n'
        G4_STATUS=SKIP
        G4_REASON="확인 입력이 y가 아니라 실행하지 않음"
        return
    fi

    ids_vars=$(jq -nc --arg id "$id" '{notificationIDs: [$id]}')
    MARK_PENDING=1
    graphql 9a mark-as-read "$GRAPHQL_URL" "$(q_mark_as_read)" "$ids_vars"
    step_ok mark-as-read && read_ok=1
    if [ "$read_ok" -eq 1 ] && recheck 9b mark-recheck-after-read "$id" absent; then
        read_seen=1
    fi
    # 읽음 처리 결과와 관계없이 원래 상태(읽지 않음)로 돌려 놓는다.
    graphql 9c mark-as-unread "$GRAPHQL_URL" "$(q_mark_as_unread)" "$ids_vars"
    if step_ok mark-as-unread; then
        unread_ok=1
        MARK_PENDING=0
        if recheck 9d mark-recheck-after-unread "$id" present; then
            unread_seen=1
        fi
    else
        printf '\n경고: 읽지 않음으로 되돌리지 못했습니다. %s 에서 위 알림을 읽지 않음으로 바꾸세요.\n' "$WEB_NOTIFICATIONS_URL" >&2
    fi

    if [ "$read_ok" -eq 1 ] && [ "$read_seen" -eq 1 ] && [ "$unread_ok" -eq 1 ] && [ "$unread_seen" -eq 1 ]; then
        G4_STATUS=PASS
        G4_REASON="두 뮤테이션 HTTP 200·errors 없음, 재조회에서 빠졌다가 돌아옴"
    else
        G4_STATUS=FAIL
        G4_REASON="$(step_brief mark-as-read); 재조회에서 빠짐=$read_seen; $(step_brief mark-as-unread); 재조회에서 돌아옴=$unread_seen"
    fi
}

if [ "$WRITE" -eq 1 ]; then
    run_write_check
fi

# ---------------------------------------------------------------------------
# 판정
# ---------------------------------------------------------------------------

# G1 / G2: 1~3번이 HTTP 200이고 errors가 없고 data.me.user.accountId가 있다.
AUTH_STATUS=FAIL
if step_ok me && step_ok notifications-unread && step_ok notifications-all \
    && jq -e '.data.me.user.accountId | type == "string" and length > 0' "$OUT/me.json" >/dev/null 2>&1; then
    AUTH_STATUS=PASS
    AUTH_REASON="1~3번 모두 HTTP 200, errors 없음, accountId 있음"
else
    AUTH_REASON="$(step_brief me); $(step_brief notifications-unread); $(step_brief notifications-all)"
    if step_ok me && ! jq -e '.data.me.user.accountId' "$OUT/me.json" >/dev/null 2>&1; then
        AUTH_REASON="$AUTH_REASON; accountId 없음"
    fi
fi

# G3: 3번의 최신 timestamp가 웹 화면의 최신 알림 시각과 같은가. 웹 화면 비교는 사람이 한다.
TS3=$(latest_timestamp "$OUT/notifications-all.json")
TS5=""
step_ran notifications-all-routed && TS5=$(latest_timestamp "$OUT/notifications-all-routed.json")
G3_STATUS=MANUAL
G3_REASON="3번 최신 $(ts_describe "$TS3")을 $WEB_NOTIFICATIONS_URL 의 최신 알림과 비교해 판정"
if [ -z "$TS3" ]; then
    G3_STATUS=SKIP
    G3_REASON="3번 응답에 알림이 없어 비교할 수 없음"
elif [ -n "$TS5" ]; then
    e3=$(ts_epoch "$TS3")
    e5=$(ts_epoch "$TS5")
    if [ -n "$e3" ] && [ -n "$e5" ] && [ "$e5" -gt "$e3" ]; then
        G3_STATUS=FAIL
        G3_REASON="5번(collabContextRoutingAri 지정)이 3번보다 최신 → P1-14를 Phase 1에 넣는다"
    fi
fi
if [ "$G3_STATUS" = MANUAL ] && [ -t 0 ]; then
    latest_msg=$(jq -r '[.data.notifications.notificationFeed.nodes[]?.headNotification] | max_by(.timestamp) | .content.message // empty' "$OUT/notifications-all.json" 2>/dev/null || true)
    printf '\nG3 확인: 3번(범위 없는 조회)의 가장 최근 알림\n      시각: %s\n      message: %s\n' "$(ts_describe "$TS3")" "$latest_msg"
    printf '      %s 의 가장 최근 알림과 같습니까? [y/n, 엔터=나중에 판정]: ' "$WEB_NOTIFICATIONS_URL"
    g3_ans=""
    IFS= read -r g3_ans || g3_ans=""
    case "$g3_ans" in
        y | Y)
            G3_STATUS=PASS
            G3_REASON="3번 최신 알림이 웹 화면과 같음(사용자 확인)"
            ;;
        n | N)
            G3_STATUS=FAIL
            if [ -n "$TS5" ]; then
                G3_REASON="3번이 웹보다 오래됨. 5번 최신 $(ts_describe "$TS5")도 웹과 다르면 중단하고 보고"
            else
                G3_REASON="3번이 웹보다 오래됨. ATL_HOST를 지정해 5번 결과를 확인해야 함"
            fi
            ;;
    esac
fi

# G5: 응답 헤더, message 언어, content.type 값을 기록했다.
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
    G5_REASON="content.type ${type_count}종, message ${message_total}건(비ASCII 포함 ${message_non_ascii}건, 영어 engagement 패턴 일치 ${message_english}건), 한도 관련 헤더: ${limit_headers:-없음}"
else
    G5_STATUS=FAIL
    G5_REASON="응답 헤더나 알림 message를 모으지 못함(알림 0건이거나 조회 실패)"
fi

# ---------------------------------------------------------------------------
# 요약
# ---------------------------------------------------------------------------

print_summary() {
    local step name http time state g1s g1r g2s g2r
    printf '\n== 단계별 결과 ==\n'
    printf '%-4s %-34s %-5s %-9s %s\n' 단계 이름 HTTP 시간 errors
    while IFS=$'\t' read -r step name http time state; do
        printf '%-4s %-34s %-5s %-9s %s\n' "$step" "$name" "$http" "${time}s" "$(errors_label "$state")"
    done <"$STEPS"

    printf '\n== 알림 시각 ==\n'
    printf '3번 notifications-all 최신:        %s\n' "$(ts_describe "$TS3")"
    if step_ran notifications-all-routed; then
        printf '5번 notifications-all-routed 최신: %s\n' "$(ts_describe "$TS5")"
    else
        printf '5번 notifications-all-routed 최신: 실행 안 됨\n'
    fi
    if step_ran notifications-all-site-endpoint; then
        printf '6번 사이트 엔드포인트 최신:        %s\n' "$(ts_describe "$(latest_timestamp "$OUT/notifications-all-site-endpoint.json")")"
    fi
    printf '4번 페이지네이션: 1페이지 %s건' "$(node_count "$OUT/notifications-flat-page1.json")"
    if step_ran notifications-flat-page2; then
        printf ', 2페이지 %s건, 2페이지 hasNextPage=%s\n' "$(node_count "$OUT/notifications-flat-page2.json")" \
            "$(jq -r '.data.notifications.notificationFeed.pageInfo.hasNextPage // "-"' "$OUT/notifications-flat-page2.json" 2>/dev/null || echo -)"
    else
        printf ', 2페이지 실행 안 됨\n'
    fi

    if [ "$AUTH_GATE" = G1 ]; then
        g1s=$AUTH_STATUS g1r=$AUTH_REASON
        g2s=SKIP g2r="scope 없는 토큰으로 실행함. scope 있는 토큰으로 --scoped 실행에서 판정"
    else
        g1s=SKIP g1r="scope 있는 토큰으로 실행함. --scoped 없이 실행에서 판정"
        g2s=$AUTH_STATUS g2r=$AUTH_REASON
    fi
    printf '\n== 판정 (docs/plan.md 9장) ==\n'
    printf '%-3s %-6s %s\n' G1 "$g1s" "$g1r"
    printf '%-3s %-6s %s\n' G2 "$g2s" "$g2r"
    printf '%-3s %-6s %s\n' G3 "$G3_STATUS" "$G3_REASON"
    printf '%-3s %-6s %s\n' G4 "$G4_STATUS" "$G4_REASON"
    printf '%-3s %-6s %s\n' G5 "$G5_STATUS" "$G5_REASON"
    printf '\n원본: %s/ (content-types.txt, analytics-keys.txt, products.txt, messages.txt, header-names.txt 포함)\n' "${OUT#"$REPO_ROOT"/}"
}

print_summary | tee "$OUT/summary.txt"

for s in "$AUTH_STATUS" "$G3_STATUS" "$G4_STATUS" "$G5_STATUS"; do
    [ "$s" != FAIL ] || exit 1
done
exit 0
