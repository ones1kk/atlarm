# scripts

## api-spike.sh — Phase 0 API 확인

Atlassian notifications GraphQL API가 API token(Basic 인증)으로 지금도 동작하는지 확인하고,
fixture와 결과 문서(`docs/api-spike-result.md`)에 쓸 응답 원본을 모은다.
명세와 판정 기준은 [docs/plan.md](../docs/plan.md) 9장 Phase 0에 있다.

필요한 것: `bash`, `curl`, `jq` (`brew install jq`)

### 실행

```sh
# P0-3: scope 없는 API token → spike-output/classic/
./scripts/api-spike.sh

# P0-4: scope 있는 API token(read:account, read:jira-work) → spike-output/scoped/
./scripts/api-spike.sh --scoped

# P0-5: 읽음 → 읽지 않음 왕복 (scope 없는 토큰) → spike-output/classic/mark-*.json
./scripts/api-spike.sh --write
```

실행하면 이메일, API token, 사이트 호스트명(선택)을 묻는다. 토큰은 입력해도 화면에 표시되지 않는다.
환경 변수 `ATL_USER`, `ATL_TOKEN`, `ATL_HOST`로 넘길 수도 있지만, 토큰은 셸 기록에 남지 않도록 프롬프트 입력을 권장한다.
`ATL_HOST`를 빈 값으로 지정하면(`ATL_HOST= ./scripts/api-spike.sh`) 호스트명을 묻지 않고 5·6·8번 단계를 건너뛴다.

`--out <이름>`으로 저장 위치를 `spike-output/<이름>/`으로 바꿀 수 있다. 실행할 때마다 그 디렉터리의 이전 결과 파일은 지워진다.

토큰 발급: <https://id.atlassian.com/manage-profile/security/api-tokens>

### 토큰을 다루는 방식

- curl에는 인증 정보를 설정 파일 형식으로 표준 입력(`curl -K -`)에 넘긴다. 프로세스 목록(`ps`)에 보이지 않는다
- 토큰 변수는 export를 풀어 curl·jq의 환경 변수에도 들어가지 않는다
- 토큰은 파일로 저장하지 않는다. `spike-output/`에는 응답과 요청 본문(쿼리, variables)만 저장한다
- 6번 단계(사이트 엔드포인트 호출)는 호스트명이 `*.atlassian.net`일 때만 인증 정보를 보낸다

### 단계

| 단계 | 호출 | 파일 이름 |
|---|---|---|
| 1 | `Me` | `me` |
| 2 | `MyNotifications` 읽지 않은 것 5개 | `notifications-unread` |
| 3 | `MyNotifications` 전체 5개 | `notifications-all` |
| 4 | `MyNotifications` flat 100개 + 다음 페이지 | `notifications-flat-page1`, `notifications-flat-page2` |
| 5 | 호스트명 → cloudId, 3번을 `collabContextRoutingAri`를 넣어 다시 호출 | `cloud-ids`, `notifications-all-routed` |
| 6 | 3번을 `https://<호스트명>/gateway/api/graphql`로 호출 | `notifications-all-site-endpoint` |
| 7 | 3번에 그룹 알림이 있으면 `RetrieveNotificationsByGroupId` | `group` |
| 8 | 3번에 Jira 알림이 있고 cloudId가 있으면 Jira REST project | `jira-project` |
| 9 | `--write`일 때만. 대상 알림의 message를 보여 주고 `y`를 입력받은 뒤 `MarkAsRead` → 재조회 → `MarkAsUnread` → 재조회 | `mark-as-read`, `mark-recheck-after-read`, `mark-as-unread`, `mark-recheck-after-unread` |

단계마다 `<이름>.json`(응답 본문), `<이름>.headers`(응답 헤더), `<이름>.request.json`(요청 본문)이 생긴다.
그 밖에 `steps.tsv`(단계별 HTTP 상태·시간·errors), `summary.txt`(화면에 출력한 요약),
G5용 `content-types.txt`, `analytics-keys.txt`, `products.txt`, `messages.txt`, `header-names.txt`가 생긴다.

9번에서 읽음 처리 뒤 오류가 나도 읽지 않음으로 되돌리는 호출은 항상 보낸다.
되돌리지 못했거나 중간에 멈췄으면 경고가 나오니, <https://home.atlassian.com/notifications>에서 그 알림을 읽지 않음으로 바꾼다.

### 판정

마지막에 G1~G5를 `PASS` / `FAIL` / `SKIP`(이번 실행에서 판정하지 않음) / `MANUAL`(사람이 확인해야 함)과 한 줄 사유로 출력한다.
`FAIL`이 하나라도 있으면 종료 코드가 1이다.

| 판정 | 질문 | 통과 조건 | 판정하는 실행 |
|---|---|---|---|
| G1 | scope 없는 토큰으로 조회가 되는가 | 1~3번이 HTTP 200, `errors` 없음, `data.me.user.accountId` 있음 | `--scoped` 없이 |
| G2 | scope 있는 토큰으로도 되는가 | G1과 같음 | `--scoped` |
| G3 | 범위 없는 조회가 최신 알림을 주는가 | 3번의 가장 최근 알림이 웹 My Notifications의 최신 알림과 같다 | 모든 실행 |
| G4 | 읽음·읽지 않음 처리가 되는가 | 두 뮤테이션이 HTTP 200, `errors` 없음, 재조회에서 알림이 빠졌다가 돌아온다 | `--write` |
| G5 | 한도·언어 정보를 모았는가 | 응답 헤더와 알림 message, `content.type`을 기록했다 | 모든 실행 |

- G3: 5번(`collabContextRoutingAri` 지정) 결과가 3번보다 최신이면 자동으로 `FAIL`이다(P1-14를 Phase 1에 넣는다).
  그렇지 않으면 3번의 최신 알림 시각과 message를 보여 주고 웹 화면과 같은지 묻는다. 엔터로 넘기면 `MANUAL`로 남는다
- G5: 사유 줄에 message 중 비ASCII 문자가 들어간 개수와 영어 engagement 규칙(` mentioned `, ` replied `, ` reacted ... to your `)에
  맞는 개수, 한도 관련 헤더 이름을 적는다. message 언어는 `messages.txt`를 열어 직접 확인한다

판정 결과는 `docs/api-spike-result.md`(P0-7)에 옮겨 적는다. `spike-output/`은 계정 데이터가 들어 있어 커밋하지 않는다(`.gitignore` 대상).
