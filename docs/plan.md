# 네이티브 macOS 메뉴 막대 알림 앱 설계·구현 계획

- 작성일: 2026-12-09
- 대상: Electron 기반 Atlassify 포크를 대체하는 Swift/SwiftUI 네이티브 앱
- 기준 소스: `setchy/atlassify` commit `dd258dda964a937559343a2e613c4ed8ea90c565` (2026-12-06, v3.17.4, MIT)
- 이름: **Atlarm** (atla + alarm, 확정. 이름이 바뀌면 실행 타깃명·bundle id·Keychain service만 바뀌도록 설계함)
- 이 문서에서 "확인함"은 소스 파일을 직접 읽었거나 이 Mac에서 직접 실행해 본 것, "미확인"은 그렇지 못한 것을 뜻한다.

---

## 0. 착수 전제조건 (이게 안 풀리면 설계가 무너진다)

| ID | 전제 | 상태 | 안 풀리면 |
|---|---|---|---|
| PRE-1 | Atlassian API token(Basic 인증)으로 `https://home.atlassian.com/gateway/api/graphql`의 `notifications` 쿼리·뮤테이션이 지금도 동작한다 | **미확인** (Phase 0의 G1에서 직접 확인) | 설계 전체 무효. OAuth 3LO는 Atlassify 유지보수자가 "notifications에는 제대로 지원되지 않는다"고 기록함(issue #129, #1077). 대체 인증 경로를 다시 조사해야 한다 |
| PRE-2 | 앱 이름 확정 | 사용자 결정 필요 | bundle id, Keychain service, 저장소 이름이 이름에 묶인다. Phase 1 첫 작업(P1-1) 전에 정한다 |
| PRE-3 | Apple Developer Program 가입 여부(연 99달러) | 사용자 결정 필요. 이 Mac의 코드 서명 인증서는 0개(확인함: `security find-identity -v -p codesigning`) | Phase 3에서만 필요. 가입하지 않으면 notarization 불가 → 9.3의 B안(소스 설치)으로 간다 |

Phase 0~2는 PRE-1, PRE-2만 풀리면 진행할 수 있다.

### 이 Mac의 개발 환경 (확인함)

- macOS 27.2.1, Apple Silicon(arm64)
- Xcode 없음. Command Line Tools만 있음: Swift 6.0.3, SDK `MacOSX15.2.sdk`, `notarytool`·`stapler` 있음, `actool`(asset catalog 컴파일러) 없음, XCTest 없음, Swift Testing(`Testing.framework`) 있음
- `gh`, `xcodegen`, `create-dmg` 없음. Homebrew는 있음
- 이 환경에서 SwiftPM 패키지(`swift-tools-version: 6.0`, `.macOS(.v14)`)로 `NSStatusItem` + `NSPopover` + SwiftUI(`onKeyPress`, `@Observable`) + `SMAppService` + `Carbon.HIToolbox` + `Network`를 쓰는 실행 타깃이 빌드되고, Swift Testing + `URLProtocol` stub 테스트가 통과하는 것을 직접 확인함
- 레포 선례: 작성자의 다른 SwiftPM macOS 앱 — SwiftPM 실행 타깃 + 라이브러리 타깃, `.macOS(.v14)`, Xcode 프로젝트 없음. 이 계획은 같은 방식을 따른다

---

## 1. 목표와 범위

### 목표

1. Electron 앱(프로세스 4개, RSS 합계 약 131MB — 사용자 제공 수치)을 단일 프로세스 네이티브 앱으로 대체한다.
   - 측정 기준: 팝오버를 닫고 10분 지난 상태에서 `ps -o rss= -p <pid>` 60MB 이하. 이 수치는 측정 전에 잡은 목표값이다(추정)
2. Atlassify v3.17.4 기능과 동등하게 만든다(3장의 표가 기준).
3. 회사 고유 정보(호스트명, 설정, 브랜드)를 코드·설정·테스트 fixture·문서 어디에도 넣지 않는다.

### 제외 (요청 범위 밖. 설계하지 않음)

- Windows·Linux 지원
- Atlassian Data Center/Server (Atlassify도 Cloud만 지원)
- 익명 사용 통계(Atlassify의 Aptabase). 넣지 않는다
- 기존 포크에만 있는 기능. fork 소스가 없어 무엇이 있는지 알 수 없다(**미확인**). 사용자가 쓰고 있는 fork 전용 동작이 있으면 Phase 2 시작 전에 목록으로 받아야 한다
- Mac App Store 배포
- 알림 본문(ADF 문서) 렌더링. Atlassify도 표시하지 않는다

---

## 2. Atlassify 소스에서 뽑은 API 명세 (확인함)

쿼리 전문은 **부록 A**에 있다. 구현자는 부록 A의 문자열을 그대로 옮긴다.

### 2.1 엔드포인트와 인증

출처: `src/renderer/utils/api/request.ts`, `src/renderer/utils/system/links.ts`

| 항목 | 값 |
|---|---|
| GraphQL | `POST https://home.atlassian.com/gateway/api/graphql` |
| Jira REST | `GET https://api.atlassian.com/ex/jira/{cloudId}/rest/api/3/project/{projectKey}` |
| 요청 본문(GraphQL) | `{"query": "<문서 문자열>", "variables": { ... }}` |
| `Authorization` | `Basic ` + base64(`{username}:{token}`). username은 Atlassian 계정 이메일 |
| `Accept` | `application/json` |
| `Content-Type` | `application/json` |
| `Cache-Control` | `no-cache` |

그 밖의 헤더(`X-ExperimentalApi` 등)는 보내지 않는다. GraphQL과 REST가 같은 헤더를 쓴다.

참고: Atlassian 공식 문서는 API token 사용 시 `https://{subdomain}.atlassian.net/gateway/api/graphql`을 안내한다. Atlassify는 사이트와 무관한 `home.atlassian.com`을 쓴다. 이 계획은 Atlassify를 따르고, Phase 0에서 두 엔드포인트를 모두 호출해 차이를 기록한다.

### 2.2 호출 목록

출처: `src/renderer/utils/api/client.ts`, `client.graphql`, `collabContextRouting.ts`

| 이름 | 종류 | variables | 쓰는 곳 |
|---|---|---|---|
| `Me` | query | 없음 | 로그인 검증, 계정 프로필 갱신(1시간마다) |
| `MyNotifications` | query | `first: 100`, `after: <cursor 또는 생략>`, `flat: !groupNotificationsByTitle`, `readState: fetchOnlyUnreadNotifications ? "unread" : null`, `collabContextRoutingAri: <아래 규칙>` | 알림 목록 |
| `RetrieveNotificationsByGroupId` | query | `groupId`, `first: <그룹 크기>`, `readState: (위와 같은 규칙)`, `collabContextRoutingAri` | 그룹 알림을 읽음 처리하기 전에 개별 ID 조회 |
| `MarkAsRead` | mutation | `notificationIDs: [String]`, `collabContextRoutingAri` | 읽음 처리 |
| `MarkAsUnread` | mutation | `notificationIDs: [String]`, `collabContextRoutingAri` | 읽지 않음 처리 |
| `RetrieveCloudIDsForHostnames` | query | `hostNames: [String]` | 호스트명 → cloudId 변환 |
| Jira REST project | GET | 경로 변수 | Jira 프로젝트 종류 판별(JSM, JPD 구분). 응답의 `projectTypeKey`만 사용. 값: `business`, `customer_service`, `product_discovery`, `service_desk`, `software` |
| `MarkGroupAsRead`, `MarkGroupAsUnread`, `RetrieveJiraProjectTypes` | — | — | `experimental/`에 정의만 있고 **쓰지 않는다**(제품별로 동작이 달라서). 옮기지 않는다. 전문은 부록 A.4에 참고용으로만 둔다 |

`collabContextRoutingAri` 규칙: cloudId가 있으면 `"ari:cloud:platform::site/{cloudId}"`, 없으면 변수 자체를 생략한다.

enum 값: `InfluentsNotificationReadState` = `read` | `unread`, `InfluentsNotificationCategory` = `direct` | `watching`.

### 2.3 폴링·재시도 상수

출처: `src/renderer/constants.ts`, `client.ts`, `hooks/useNotifications.ts`, `hooks/useAccounts.ts`, `main/handlers/system.ts`

| 항목 | 값 |
|---|---|
| 알림 폴링 주기 | 60초. 창이 숨겨져 있어도 계속 |
| 계정 프로필 갱신 주기 | 1시간 |
| 실패 시 재시도 | 1회, 30초 뒤 |
| 즉시 다시 가져오는 경우 | 네트워크 복구, 시스템 잠자기에서 깨어남, 화면 잠금 해제, 창이 포커스를 얻었는데 마지막 조회가 60초보다 오래됨 |
| 페이지 크기 | 100 (API가 강제하는 상한이라고 주석에 적혀 있음) |
| 계정당 최대 수집 개수 | 999 |

### 2.4 페이지네이션 (`pagination.ts`)

한 범위(scope: cloudId 하나 또는 범위 없음)에 대해 `after` cursor로 순차 조회한다. 다음 조건 중 하나면 멈춘다.

1. 이번 페이지의 `nodes`가 비어 있다
2. 누적 개수가 999 이상이다 → 이때 페이지가 비어 있지 않았다면 `hasMoreNotifications = true`
3. `pageInfo.endCursor`가 없다
4. `endCursor`가 방금 보낸 `after`와 같다
5. `endCursor`가 이미 본 cursor다

주의(소스 주석에 기록된 API 특이 동작):
- `pageInfo.hasNextPage`는 마지막 페이지에서도 항상 `true`다. **종료 판단에 쓰지 않는다**
- 100개보다 적은 페이지(예: 99개) 뒤에 다음 페이지가 더 있을 수 있다. 짧은 페이지를 끝으로 보면 안 된다
- 응답에 `errors`가 있으면 그 계정 조회 전체를 `BAD_REQUEST`로 실패 처리한다

계정에 cloudId가 확인된 호스트명 힌트가 1개 이상 있으면 cloudId마다 범위 조회를 병렬로 하고 합친다: `headNotification.notificationId` 기준 중복 제거(뒤 범위 결과가 덮어씀) → `timestamp` 내림차순 정렬 → `unseenNotificationCount`는 합산 → `hasMoreNotifications`는 하나라도 true면 true. 힌트가 없으면 범위 없는 조회 1회.

### 2.5 응답 → 화면 모델 변환 (`transform.ts`)

| 화면 모델 필드 | 원본 |
|---|---|
| `id` | `headNotification.notificationId` |
| `message` | `headNotification.content.message` |
| `readState` | `headNotification.readState` |
| `updatedAt` | `headNotification.timestamp` (ISO 8601) |
| `type` | `headNotification.content.type` |
| `url` | `headNotification.content.url` (null 가능) |
| `path` | `headNotification.content.path[0]` (없으면 null): `title`, `url`, `iconUrl` |
| `entity` | `headNotification.content.entity` (null 가능): `title`, `url`, `iconUrl` |
| `category` | `headNotification.category` |
| `actor` | `headNotification.content.actor`: `displayName`, `avatarURL` |
| `product` | 2.6의 추론 결과 |
| `group` | `groupId`, `groupSize`, `additionalActors[]` |

null 가능 여부는 부록 A.5의 타입을 따른다. `notificationId`, `timestamp`, `readState`, `category`, `content.type`, `content.message`, `groupId`, `groupSize`만 non-null이다.

알림을 열 때 쓰는 URL: `entity.url` → 없으면 `content.url` → 없으면 `https://home.atlassian.com/notifications`.

### 2.6 제품 추론 (`products/inference.ts`)

`analyticsAttributes`에서 key가 `registrationProduct`, `subProduct`인 항목의 value를 소문자로 바꿔서 본다.

| `registrationProduct` | 조건 | 제품 |
|---|---|---|
| `bitbucket` | | bitbucket |
| `compass` | | compass |
| `confluence` | | confluence |
| `jira` | `subProduct`가 `core` 또는 `software` | jira |
| `jira` | `subProduct`가 `servicedesk` | jira_service_management |
| `jira` | 그 밖 | Jira 프로젝트 종류 조회(아래) |
| `opsgenie` | | jira_service_management |
| `people-and-teams-collective` | | teams |
| `post-office` | message가 `Rovo Dev session is waiting for your input`과 같거나 `AI generated code`를 포함 | rovo_dev |
| `post-office` | message가 `Rovo Dev has created a pull request`로 시작 | bitbucket |
| `post-office` | 그 밖 | atlassian |
| `rovo` | | rovo |
| `team-central` | | home |
| 그 밖 또는 없음 | | atlassian |

Jira 프로젝트 종류 조회: `content.path`가 비어 있으면 jira. 아니면 `path[0].url`의 호스트명 → `RetrieveCloudIDsForHostnames`로 cloudId(호스트명별 캐시) → `path[0].title`을 `-`로 자른 첫 조각을 프로젝트 키로 보고 Jira REST 호출(프로젝트 키별 캐시) → `product_discovery`면 jira_product_discovery, `service_desk`면 jira_service_management, 그 밖과 모든 실패는 jira.

제품 표시 이름: atlassian=Atlassian, bitbucket=Bitbucket, compass=Compass, confluence=Confluence, home=Home, jira=Jira, jira_product_discovery=Jira Product Discovery, jira_service_management=Jira Service Management, rovo=Rovo Chat, rovo_dev=Rovo Dev, teams=Teams. 제품 홈 URL은 bitbucket만 있다(`https://bitbucket.org`).

### 2.7 제품별 표시 규칙 (`products/strategies/*`)

| 규칙 | 기본 | 제품별 예외 |
|---|---|---|
| 본문 줄 | `entity.title` (없으면 빈 문자열) | rovo_dev: `"{message} for {url 경로의 마지막 조각}"` |
| 꼬리 줄 | `path.title`, path가 없으면 제품 표시 이름 | bitbucket: `entity.url`을 `/`로 잘라 4·5번째 조각을 `/`로 이은 값(워크스페이스/저장소). home: `path.url`이 `/(goal\|project)/{key}/about` 형태면 `"{key}{path.title}"`에서 `Atlassian Home`, `Goals` 문자열을 제거 |
| 아바타 모양 | 원 | compass: message에 `a scorecard`가 있으면 사각형 |
| actor 종류 | user | rovo, rovo_dev: rovo. bitbucket: `actor.displayName`이 `Rovo Dev`이거나 message가 `Rovo Dev has created a pull request`이면 rovo. compass: message에 `a scorecard`가 있으면 automation |

actor 종류 판정 순서(`filters/actor.ts`): `actor.displayName`이 없으면 automation → `Automation for`로 시작하면 automation → 위 표의 제품별 규칙.

### 2.8 필터 (`filters/*`)

| 필터 묶음 | 값 | 판정 |
|---|---|---|
| engagement | mention, comment, reaction | message에 `" mentioned "` 포함 → mention. `" replied "` 포함 → comment. 정규식 `/ reacted.+to your /` 일치 → reaction. 위에서부터 먼저 맞는 것. 아무것도 아니면 null |
| category | direct, watching | `category`와 같음 |
| actor | user, rovo, automation | 2.7의 actor 종류 |
| readState | unread, read | `readState`와 같음 |
| product | 2.6의 제품 11종 | `product.type`과 같음 |

- 묶음 안에서는 OR, 묶음 사이는 AND. 비어 있는 묶음은 적용하지 않는다
- 필터는 API를 다시 부르지 않고 가져온 데이터에만 적용한다
- 메뉴 막대의 개수, 시스템 알림 대상도 필터를 적용한 결과로 계산한다
- 필터 화면은 값마다 현재 데이터에서 해당하는 알림 개수를 보여 준다

주의: engagement 판정과 2.6·2.7의 일부 규칙은 **영어 message 문자열**에 의존한다. Atlassian 계정 언어가 영어가 아니면 message가 번역되어 내려올 수 있고(미확인), 그러면 이 규칙들이 맞지 않는다. Phase 0에서 확인한다(P0-3의 6번).

### 2.9 그룹핑과 정렬 (`group.ts`, `fetch.ts`)

- "제목으로 묶기"(`groupNotificationsByTitle`, 기본 켜짐)는 서버 기능이다. `flat: false`로 조회하면 서버가 묶어서 대표 알림(`headNotification`) + `groupSize` + `additionalActors`를 준다
- `groupSize > 1`이면 그룹 알림이다. 행에 `+{groupSize-1} update(s) from {additionalActors[0].displayName}`(actor가 2명 이상이면 뒤에 ` and others`, actor가 없으면 `+N other update(s)`)를 표시한다
- "제품으로 묶기"(`groupNotificationsByProduct`, 기본 꺼짐)는 클라이언트 기능이다. 처음 나온 제품 순서로 묶고, `groupNotificationsByProductAlphabetically`가 켜져 있으면 제품 type 문자열 순으로 정렬한다
- 표시 순서 고정: 조회 직후 계정 순서 → (제품 묶기가 켜져 있으면 제품 묶음 순서) → 서버 응답 순서로 `order` 번호를 매기고, 화면은 `order` 오름차순으로 그린다. 읽음 처리로 일부가 빠지거나 복구되어도 순서가 바뀌지 않게 하려는 장치다

### 2.10 읽음 처리 (`hooks/useNotifications.ts`, `postProcess.ts`, `mutations.ts`)

1. 대상 알림은 모두 같은 계정이어야 한다
2. 화면을 먼저 바꾼다(낙관적 갱신). 진행 중인 조회는 취소한다
   - 대상의 `readState`를 바꾼다
   - 동작이 "읽음"이고 `delayNotificationState == false`이고 `fetchOnlyUnreadNotifications == true`이면 목록에서 바로 뺀다(빼기 전에 350ms 퇴장 애니메이션)
   - 그 밖에는 목록에 남긴다(다음 조회 때 정리됨)
3. 대상 알림을 cloudId별로 나눈다: 알림 `url`의 호스트명을 계정의 호스트명 힌트와 대소문자 무시하고 비교해 cloudId를 찾는다. 못 찾으면 범위 없음
4. 묶음마다: 그룹이 아닌 알림은 자기 `id`, 그룹 알림은 `RetrieveNotificationsByGroupId(groupId, first: groupSize)`로 얻은 모든 `notificationId` → 합쳐서 `MarkAsRead` 또는 `MarkAsUnread` 호출
5. 묶음이 실패하면 그 묶음의 알림만 원래 상태로 되돌리고, 알림별로 실패 표시(경고 아이콘 + 오류 설명)를 남긴다. 성공한 묶음은 그대로 둔다

### 2.11 새 알림 감지와 시스템 알림 (`fetch.ts#getNewNotifications`, `system/native.ts`, `preload/index.ts`)

- 계정별로 직전 조회 결과의 id 집합과 비교해 새로 생긴 알림을 찾는다(필터 적용 전 데이터로 비교하고, 찾은 것에 필터를 적용)
- 1건: 제목 = `message`, 본문 = 꼬리 줄 + (`entity.title`이 있으면 `": {entity.title}"`). 클릭하면 창을 숨기고 알림 URL을 연다
- 2건 이상: 제목 = 앱 이름, 본문 = `You have {count} notifications`. 클릭하면 창을 연다
- 시스템 알림 자체는 무음으로 띄우고, 소리는 앱이 따로 재생한다(음량 설정: 0~100, 10 단위, 기본 20)
- 조회 중이거나, 전체 오류거나, 모든 계정이 오류면 알리지 않는다
- Atlassify는 앱 시작 후 첫 조회에서 이전 결과가 없으므로 전부를 새 알림으로 본다

### 2.12 메뉴 막대 표시 (`system/tray.ts`, `main/handlers/tray.ts`)

- 제목(개수): 온라인이고, 오류 난 계정이 없고, 개수 > 0이고, `showNotificationsCountInTray`가 켜져 있을 때 `"{개수}"`, 더 있으면 뒤에 `+`
- 아이콘: 오류 난 계정이 하나라도 있으면 error → 오프라인이면 offline → 개수 > 0이고 `useUnreadActiveIcon`이면 active → 그 밖에는 idle(`useAlternateIdleIcon`이면 밝은 변형)
- 오른쪽 클릭 메뉴: Check for updates, Show/Hide, Developer(로그 보기, 저장소 방문, 앱 초기화 등), Visit Website, Quit

### 2.13 오류 분류 (`api/errors.ts`)

오프라인 → OFFLINE. 네트워크 오류 → NETWORK. GraphQL `errors` → BAD_REQUEST. HTTP 401 또는 404 → BAD_CREDENTIALS. 그 밖 → UNKNOWN. 모든 계정이 같은 오류면 화면 전체에 오류를 표시하고, 아니면 계정별로 표시한다.

### 2.14 키보드 단축키 (`constants/keybindings.ts`, `hooks/useGlobalShortcuts.ts`, `hooks/useKeyboardNavigation.ts`)

입력란에 포커스가 있거나 Cmd·Ctrl·Option이 눌려 있으면 무시한다. 대소문자 구분 없음.

| 키 | 동작 | 허용 조건 |
|---|---|---|
| `h` | 알림 화면으로 | 항상 |
| `n` | 웹의 My Notifications(`https://home.atlassian.com/notifications`) 열기 | 로그인 상태 |
| `u` | 읽지 않은 것만 보기 전환 | 로그인 상태이고 최초 로딩 중이 아님 |
| `p` | 제품으로 묶기 전환 | 로그인 상태 |
| `t` | 제목으로 묶기 전환 | 로그인 상태 |
| `f` | 필터 화면 열기/닫기 | 로그인 상태 |
| `r` | 새로 고침(알림 화면이 아니면 알림 화면으로 이동 후) | 최초 로딩 중이 아님 |
| `s` | 설정 화면 열기/닫기 | 로그인 상태 |
| `a` | 계정 화면 열기 | 로그인 상태이고 설정 화면에 있을 때 |
| `q` | 앱 종료 | 로그아웃 상태이거나 설정 화면에 있을 때 |
| `↑` `↓` | 알림 사이 이동(포커스가 없을 때 `↓`는 첫 항목, `↑`는 마지막 항목) | 알림 화면 |
| `Shift+↑` / `Shift+↓` | 첫 / 마지막 알림 | 알림 화면 |
| `Enter` | 포커스된 알림 열기 | 알림 화면 |
| `a` | 포커스된 알림의 읽음 상태 전환 | 알림 화면 |

`a`는 설정 화면에서는 계정 화면, 알림 화면에서는 읽음 전환이다(화면이 달라 겹치지 않는다). 창이 포커스를 잃으면 알림 포커스를 지운다.

전역 단축키: `Cmd+Shift+G`로 창 열기/닫기. 설정에서 켜고 끌 수만 있다(키 변경 불가). 기본 켜짐.

### 2.15 설정 목록과 기본값 (`stores/defaults.ts`, `stores/types.ts`)

| 묶음 | 키 | 기본값 | 뜻 |
|---|---|---|---|
| Appearance | `language` | en | en, de, es, fr |
| | `theme` | LIGHT | SYSTEM, LIGHT, DARK |
| | `zoomPercentage` | 100 | 화면 확대율 |
| | `showAccountHeader` | true | 계정 머리줄 표시 |
| Notifications | `markAsReadOnOpen` | true | 알림을 열면 읽음 처리 |
| | `delayNotificationState` | false | 읽음 처리 후에도 다음 조회까지 목록에 남김 |
| | `fetchOnlyUnreadNotifications` | true | 읽지 않은 것만 조회 |
| | `groupNotificationsByProduct` | false | 제품으로 묶기 |
| | `groupNotificationsByProductAlphabetically` | false | 제품 묶음을 알파벳순으로 |
| | `groupNotificationsByTitle` | true | 제목으로 묶기(서버) |
| Tray | `showNotificationsCountInTray` | true | 메뉴 막대에 개수 표시 |
| | `useUnreadActiveIcon` | true | 읽지 않은 알림이 있으면 강조 아이콘 |
| | `useAlternateIdleIcon` | false | 어두운 메뉴 막대용 밝은 idle 아이콘 |
| System | `openLinks` | FOREGROUND | 링크를 앞에서 / 뒤에서 열기 |
| | `keyboardShortcutEnabled` | true | 전역 단축키 |
| | `showSystemNotifications` | true | 시스템 알림 |
| | `playSoundNewNotifications` | true | 새 알림 소리 |
| | `notificationVolume` | 20 | 소리 크기 |
| | `enableAnonymousAnalytics` | true | 익명 통계(코드의 기본값. FAQ 문서는 "기본 꺼짐"이라고 적혀 있어 서로 다르다) |
| | `keepWindowOnBlur` | false | 포커스를 잃어도 창 유지 |
| | `useX11Backend` | false | Linux 전용 |
| | `openAtStartup` | true | 로그인 시 자동 실행 |

필터 상태(`engagementStates`, `categories`, `readStates`, `products`, `actors`)는 설정과 따로 저장하며 기본값은 모두 빈 배열이다. 설정 화면에는 "설정 초기화"가 있다.

### 2.16 계정 (`stores/useAccountsStore.ts`, `routes/Login.tsx`)

- 계정 필드: `id`(Atlassian accountId), `username`(이메일), `token`(암호화 저장), `name`, `avatar`, `hostnameHints: [{hostname, cloudId?}]`
- 로그인: username + token 입력 → `Me` 호출 성공 → 계정 추가. 같은 username(앞뒤 공백 제거, 대소문자 무시)은 추가할 수 없다
- 호스트명 힌트 추가: 앞뒤 공백 제거·소문자 변환 → 중복이면 거부 → `RetrieveCloudIDsForHostnames`로 cloudId를 얻지 못하면 거부("Could not resolve this host name to a site")
- 계정 갱신(1시간마다, 잠에서 깨어날 때): `Me` + 힌트가 있으면 cloudId 다시 조회
- 계정 화면: 계정별 프로필 열기(`https://home.atlassian.com/people/{accountId}`), 새로 고침, 로그아웃, 호스트명 관리, 새 계정 추가
- 계정 머리줄: 아바타·이름(클릭 시 프로필), 개수(999 초과면 `999+`), My pull requests(`https://bitbucket.org`), 계정 전체 읽음 처리(확인 대화상자), 접기/펴기
- 제품 머리줄: 제품명·개수(제품 홈 URL이 있으면 클릭 시 열기), 제품 전체 읽음 처리, 접기/펴기
- 토큰 발급 페이지: `https://id.atlassian.com/manage-profile/security/api-tokens`
- 토큰 안내 문서: `https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/#Create-an-API-token-with-scopes`

---

## 3. 기능 동등성 표와 의도적으로 다르게 하는 것

### 3.1 그대로 옮기는 것

2장의 2.1~2.14, 2.16 전부. 단계 배정은 9장 참고.

### 3.2 의도적으로 다르게 하는 것

| Atlassify | 네이티브 앱 | 이유 |
|---|---|---|
| 앱 시작 후 첫 조회 결과 전부를 새 알림으로 보고 시스템 알림·소리를 낸다 | 계정별 첫 성공 조회는 기준선으로만 저장하고 알리지 않는다 | 앱을 켤 때마다 "You have N notifications"가 뜨는 것을 없앤다 |
| `theme` 기본 LIGHT | 기본 SYSTEM | macOS 관례 |
| `useAlternateIdleIcon` 설정 | 없앰 | template 이미지는 메뉴 막대 밝기에 자동으로 맞는다 |
| `zoomPercentage`, `language`, `useX11Backend`, `enableAnonymousAnalytics` | 없앰 | 확대는 웹뷰 기능. 언어는 macOS의 앱별 언어 설정을 따른다(영어·한국어 제공). X11은 Linux 전용. 통계는 넣지 않는다 |
| `openAtStartup` 기본 true(사용자 동의 없이 등록) | 기본 false, 설정에서 켠다 | 로그인 항목을 묻지 않고 등록하지 않는다 |
| 토큰이 만료되면 계정을 지우고 다시 추가 | 계정 관리 화면에 "토큰 교체" | API token 수명이 최대 365일이라 주기적으로 겪는 일이다 |
| 그룹 ID 조회가 실패하면 로그만 남기고 나머지 ID로 뮤테이션을 호출(ID가 0개여도 호출) | 그룹 ID 조회 실패는 그 알림의 실패로 처리하고, ID가 0개면 뮤테이션을 호출하지 않는다 | 화면에는 읽음으로 보이는데 서버에는 반영되지 않는 상태를 막는다 |
| 로그인 검증이 HTTP 성공 여부만 본다 | `data.me.user.accountId`가 있어야 성공 | 200 응답에 `errors`만 온 경우를 걸러 낸다 |
| HTTP 401, 404 → BAD_CREDENTIALS | 401, 403, 404 → BAD_CREDENTIALS | 권한 부족도 사용자가 토큰을 손봐야 풀린다 |
| 실패하면 종류와 무관하게 30초 뒤 1회 재시도 | 네트워크 오류일 때만 30초 뒤 1회 재시도. HTTP 429는 `Retry-After`까지 대기, 5xx는 다음 폴링까지 대기 | Atlassian GraphQL 문서가 "5xx는 재시도하지 말 것", "429는 RETRY-AFTER 헤더를 따를 것"이라고 안내한다 |
| Atlassian 제품 로고(`@atlaskit/logo`) | SF Symbols + 제품명 텍스트 | 개인 저장소에 Atlassian 상표 이미지를 넣지 않는다 |
| 자동 업데이트(electron-updater) | Phase 3까지 없음. 8.10 참고 | 비공개 저장소에서는 인증 없이 업데이트 파일을 받을 수 없다 |
| 설정·필터·계정이 창 안의 화면 전환 | 같음(팝오버 안에서 전환) | 메뉴 막대 전용 앱(Dock 아이콘 없음)에서 별도 설정 창은 활성화·포커스 처리가 까다롭다 |

---

## 4. 위험

| ID | 위험 | 근거 | 대응 |
|---|---|---|---|
| R1 | `notifications` GraphQL은 공개 스키마에 있지만 외부 클라이언트용으로 보장된 API가 아니다. 응답은 200인데 동작이 조용히 바뀐 전례가 있다 | Atlassify issue #3207: 2026-06-15 이후 일부 테넌트에서 `collabContextRoutingAri` 없이 조회하면 오래된 알림만 내려옴(원인은 Atlassian이 확인해 준 적 없음. 보고자들의 추정). 소스 주석: `hasNextPage`가 항상 true, 짧은 페이지, `bodyItems`를 쿼리에 넣어야 Confluence "shared a page with you" 알림이 누락되지 않음 | API 계층을 `AtlassianAPI` 모듈 하나로 격리. 쿼리 문자열은 파일 하나. 디코딩은 non-null 8개 필드 외에는 전부 optional. `scripts/api-spike.sh`를 릴리스 전 점검 스크립트로 계속 쓴다. Atlassify 저장소 릴리스를 구독해 API 관련 수정을 따라간다 |
| R2 | 인증 수단이 API token(Basic) 하나뿐이다 | Atlassify issue #129(Atlassian SSO, blocked), #1077(OAuth가 notifications에 제대로 지원되지 않음) — 유지보수자 기록이며 내가 직접 검증하지 않음 | PRE-1. 대체 수단 없음을 받아들이고 진행. 깨지면 설계 재검토 |
| R3 | "2026-10-31 이후 notifications 관련 GraphQL이 API token을 받지 않는다"는 이야기의 사실 여부 | **미확인.** community.atlassian.com 검색이 두 번 모두 HTTP 429로 막혀 원문을 보지 못했다. 확인한 것: (1) developer.atlassian.com changelog 첫 페이지와 "API token", "without scopes" 검색 결과에 그런 공지가 없다. (2) Atlassify는 2026-12-06 최신 commit에서도 같은 엔드포인트에 Basic 인증을 쓰고, 2026-11-04·11-10에 릴리스를 냈으며, 10~12월에 인증 실패 issue가 검색되지 않는다. (3) 개발자 커뮤니티 topic 92510(2025-05~07)에는 scope 없는 토큰의 종료 날짜가 없다 | 오늘(2026-12-09)이 이미 그 날짜 뒤다. Phase 0의 G1이 통과하면 적어도 사용자의 테넌트·토큰에서는 사실이 아닌 것으로 확정된다. 지금 쓰는 Electron 앱이 새 알림을 받고 있다면 그것도 같은 증거다 |
| R4 | scope 있는 API token으로 `notifications`가 되는지 불명확 | Atlassify FAQ(2026-08-15 갱신)는 scope 토큰을 권장하며 `read:account`, `read:jira-work`를 안내한다. 반면 issue #2837(2026-07-31, 열려 있음, blocked)은 "notifications 쿼리가 scope 토큰 마법사의 scope를 지원하지 않는다"고 한다. 두 기록이 서로 다르다. Atlassian 문서는 scope 토큰이 `api.atlassian.com` 경유 REST를 대상으로 한다고 안내하며 GraphQL은 언급하지 않는다 | Phase 0의 G2에서 두 종류 토큰을 모두 시험하고, 결과에 따라 로그인 화면 안내 문구를 정한다 |
| R5 | API token 수명·회수 정책 | Atlassian 문서: 만료 1~365일. changelog 2026-12-04: 2027-03-01부터 90일 동안 쓰지 않은 개인 API token은 자동 회수 | 매분 폴링하는 앱이라 "미사용 회수"에는 걸리지 않는다. 만료는 BAD_CREDENTIALS 화면에서 "토큰 교체"로 처리 |
| R6 | 호출 한도 | Atlassian GraphQL 문서: 사용자별 비용 기반, 기본 분당 10,000 points. 초과 시 HTTP 429 + `RETRY-AFTER`(예시가 초가 아니라 `2021-05-10T11:00Z` 같은 시각). 쿼리별 비용은 **미확인** | 평소 호출량은 계정당 분당 1회 수준(알림 100개 초과 시 페이지 수만큼, 호스트명 힌트 수만큼 곱). 이전 기간에 Electron 앱과 같이 켜 두면 같은 사용자 한도를 나눠 쓴다. `Retry-After`는 초와 시각 두 형식 모두 해석 |
| R7 | 테넌트에 따라 `collabContextRoutingAri` 없이는 오래된 목록이 온다 | R1과 같은 issue. 어떤 테넌트가 해당하는지 기준이 알려져 있지 않다 | Phase 0의 G3에서 웹 화면과 최신 알림 시각을 비교. 해당하면 호스트명 힌트 기능을 Phase 1로 당긴다(P1-14) |
| R8 | engagement 필터와 일부 제품 추론이 영어 message에 의존 | 2.8 | Phase 0에서 계정 언어별 message를 확인. 영어가 아닌 message가 오면 `content.type`이나 `analyticsAttributes`로 판정할 수 있는지 조사하는 작업을 Phase 2에 추가(P2-2의 선행 조건) |
| R9 | 서명 인증서가 없어 배포 파일이 Gatekeeper에 막힌다 | PRE-3 | 9.3 |
| R10 | 개발 중 ad-hoc 서명은 빌드할 때마다 서명 식별값이 달라져 Keychain 접근 확인 창이 매번 뜬다 | macOS Keychain의 접근 제어가 코드 서명에 묶인다 | `CODESIGN_IDENTITY` 환경 변수가 있으면 그 인증서로 서명(P1-12). 개발용 자체 서명 인증서를 한 번 만들어 쓴다 |
| R11 | Dock 아이콘 없는 앱은 App Nap 대상이라 타이머가 늦어질 수 있다 | macOS 동작. 이 앱에서 실제로 얼마나 늦어지는지는 **미확인** | P2-13에서 1시간 측정 후 기준(간격 120초 초과)에 따라 `ProcessInfo.beginActivity` 적용 여부 결정 |
| R12 | Xcode가 없다 | 0장 | 8.2의 결정으로 흡수. 다중 아키텍처 빌드는 9.3 참고 |
| R13 | 기존 포크 전용 기능 누락 | fork 소스 없음 | 1장 제외 항목. 사용자 확인 필요 |
| R14 | 이름·상표 | 앱 이름에 Atlassian 상표를 쓰지 않는다. 후보 이름의 상표·기존 앱 중복은 **미확인** | 7장. README에 "Atlassian과 무관한 비공식 앱" 문구 |

---

## 5. 대안 비교와 결정

### 5.1 최소 macOS 버전 → **macOS 14 (Sonoma)**

결정이 갈리는 지점:

- macOS 13: `SMAppService`, `MenuBarExtra`의 최소 버전. 그러나 `@Observable`(Observation)과 `onKeyPress`가 없다 → 상태 관리를 `ObservableObject`로, 키 입력을 전부 AppKit으로 써야 한다
- macOS 14: `@Observable`, `onKeyPress`, `ContentUnavailableView`, `SettingsLink` 사용 가능. 레포 선례와 같다. 현재 Command Line Tools의 SDK(15.2)로 빌드된다(확인함)
- macOS 15 이상: 이 앱에 꼭 필요한 API가 없다. macOS 26 전용 디자인 API는 현재 SDK(15.2)에 없다

재검토 조건: 사용할 동료 전원이 macOS 15 이상인 것이 확인되고 15 이상 전용 API가 필요해지면 올린다. 동료들의 macOS 버전 분포는 **미확인**이다.

### 5.2 메뉴 막대 구현 → **`NSStatusItem` + `NSPopover` (내용은 SwiftUI)**

`MenuBarExtra(.window)`가 코드가 더 적다(약 50줄 차이). 그런데 Atlassify 동등성에 필요한 세 가지를 공개 API로 할 수 없다.

| 필요한 동작 | `MenuBarExtra` | `NSStatusItem` + `NSPopover` |
|---|---|---|
| 전역 단축키(`Cmd+Shift+G`)로 창 열기/닫기 | 창을 코드로 여닫는 API 없음(macOS 15 SDK 기준. 이후 버전에 추가됐는지는 **미확인**) | `popover.show` / `performClose` |
| 상태 아이콘 오른쪽 클릭 메뉴 | 불가 | `button.sendAction(on: [.leftMouseUp, .rightMouseUp])`로 구분 |
| 포커스를 잃어도 창 유지(`keepWindowOnBlur`) | 불가 | `popover.behavior`를 `.transient` ↔ `.applicationDefined`로 전환 |
| 열림/닫힘 시점 통지(열 때 조회, 닫을 때 포커스 초기화, 닫힌 동안 뷰 해제) | 없음 | `NSPopoverDelegate` |

이 세 기능을 범위에서 빼면 `MenuBarExtra`가 낫다. Phase 2 범위에 들어 있으므로 중간에 갈아엎지 않도록 처음부터 `NSStatusItem`으로 간다.

재검토 조건: `NSPopover`에서 포커스·키 입력 문제가 Phase 1 검증(P1-13)에서 재현되면 테두리 없는 `NSPanel`(`.nonactivatingPanel`)로 바꾼다. `PopoverController` 한 파일만 바뀌게 설계한다(8.3).

### 5.3 SwiftPM vs Xcode 프로젝트 → **SwiftPM 패키지 하나 + 번들 조립 스크립트**

결정이 갈리는 지점은 "Xcode가 대신 해 주는 일을 스크립트로 직접 할 것인가"다.

| 항목 | SwiftPM + 스크립트 | Xcode 프로젝트(XcodeGen 포함) |
|---|---|---|
| 지금 이 Mac에서 빌드 | 됨(확인함) | Xcode 설치 필요 |
| `.app` 번들, `Info.plist`, entitlements | `scripts/bundle.sh`가 조립 | 자동 |
| 앱 아이콘, 이미지 | `iconutil`로 `.icns` 생성, SF Symbols 사용. asset catalog 못 씀 | asset catalog |
| 서명·notarization | `codesign`, `notarytool` 직접 호출(둘 다 있음) | `xcodebuild archive` |
| Sparkle 같은 내장 framework | framework 복사, rpath, 중첩 서명을 직접 해야 함(손이 많이 감) | 자동 |
| 구현을 CLI 에이전트가 수행 | 전부 텍스트 파일 | `.pbxproj`는 사람이 손으로 고치기 어려움. XcodeGen이면 가능 |
| 레포 선례 | 작성자의 다른 SwiftPM 앱과 같음 | 없음(이 사용자의 레포에서 처음) |

SwiftPM을 고른다. 받아들이는 불편: asset catalog 없음, 번들 스크립트 유지, Sparkle 도입 시 추가 작업.

재검토 조건: Sparkle을 도입하기로 하는 시점(8.10), 또는 번들 스크립트가 서명 문제로 두 번 이상 깨지는 경우 → 실행 타깃만 Xcode 앱 타깃(XcodeGen `project.yml`)으로 옮긴다. 로직·화면은 전부 라이브러리 타깃에 두므로 옮기는 범위는 `Sources/Atlarm/`와 `Support/`뿐이다.

SwiftPM으로 앱 번들을 만들 때 지킬 것:
- 라이브러리·실행 타깃에 `resources:`를 선언하지 않는다. 선언하면 SwiftPM이 `<패키지>_<타깃>.bundle`을 만들고 `Bundle.module`이 `Bundle.main.bundleURL`, 곧 `.app` 최상위에서 그것을 찾는데(Swift 6.0 기준), 최상위에 파일을 두면 코드 서명이 깨진다. 리소스는 `Support/Resources/`에 두고 스크립트가 `Contents/Resources/`로 복사하며 코드에서는 `Bundle.main`으로 읽는다. 테스트 타깃의 fixture는 `resources:`를 써도 된다
- 진입점 파일 이름을 `main.swift`로 하지 않고 `@main`을 쓴다

### 5.4 테스트 프레임워크 → **Swift Testing**

Command Line Tools에는 XCTest가 없고 Swift Testing만 있다(확인함). Xcode가 있는 환경에서도 그대로 동작한다.

### 5.5 서드파티 의존성 → **Phase 0~2는 0개**

전역 단축키는 Carbon `RegisterEventHotKey`를 직접 감싼다(약 60줄, 손쉬운 사용 권한 불필요). 키를 바꾸는 기능은 Atlassify에도 없으므로 녹화 UI가 있는 라이브러리가 필요 없다. 재검토 조건: 단축키 변경 기능을 넣기로 하면 `KeyboardShortcuts` 패키지를 검토한다.

---

## 6. 아키텍처

### 6.1 모듈

```
Package.swift                      swift-tools-version: 6.0, platforms: [.macOS(.v14)]
Sources/
  AtlassianAPI/                    Foundation만 의존. 네트워크와 DTO
  NotifierCore/                    AtlassianAPI 의존. 도메인, 상태, 정책. AppKit·SwiftUI import 금지
  NotifierPlatform/                NotifierCore 의존. Security, UserNotifications, ServiceManagement, Carbon, Network, AppKit
  NotifierUI/                      NotifierCore 의존. SwiftUI 화면
  Atlarm/                          실행 타깃. 위 4개를 조립(진입점, AppDelegate)만 한다
Tests/
  AtlassianAPITests/               URLProtocol stub, JSON fixture
  NotifierCoreTests/
Support/
  Info.plist  Atlarm.entitlements  AppIcon.icns  Resources/(en.lproj, ko.lproj)
scripts/
  api-spike.sh  bundle.sh  run-dev.sh  release.sh  install.sh
docs/
  api-spike-result.md  INSTALL.md
```

라이브러리 타깃 이름에 앱 이름을 넣지 않는다. 앱 이름이 바뀌면 `Sources/Atlarm/` 디렉터리명, `Package.swift`의 실행 타깃명, `Support/Info.plist`, `Support/*.entitlements`, `scripts/*.sh`의 `APP_NAME` 변수만 바꾼다.

의존 방향: `Atlarm` → `NotifierUI`, `NotifierPlatform` → `NotifierCore` → `AtlassianAPI`. `NotifierUI`와 `NotifierPlatform`은 서로 의존하지 않는다.

### 6.2 타입 배치

**AtlassianAPI**

| 파일 | 내용 |
|---|---|
| `GraphQLDocuments.swift` | `enum GraphQLDocuments`에 부록 A.1~A.3의 문자열 상수 6개: `me`, `myNotifications`, `notificationsByGroupId`, `markAsRead`, `markAsUnread`, `cloudIDsForHostnames` |
| `Credentials.swift` | `struct Credentials: Sendable { username: String; token: String }`, `var basicAuthorizationHeader: String` |
| `Endpoints.swift` | `graphQL = URL("https://home.atlassian.com/gateway/api/graphql")`, `jiraProject(cloudID:projectKey:)` |
| `Responses.swift` | `Decodable` DTO. 부록 A.5의 nullability 그대로. `bodyItems`는 쿼리에는 넣되 DTO에는 선언하지 않는다(디코딩 생략으로 메모리 절약) |
| `APIError.swift` | `enum APIError: Error, Equatable { unauthorized(status: Int), rateLimited(retryAt: Date?), server(status: Int), graphQL(messages: [String]), transport(URLError.Code), decoding(String) }` |
| `RetryAfter.swift` | `static func parse(_ header: String?, now: Date) -> Date?` — 정수 초, ISO 8601 시각(`2021-05-10T11:00Z` 형태 포함), HTTP-date 세 형식 |
| `AtlassianClient.swift` | 아래 프로토콜과 `URLSession` 구현 |

```swift
public protocol AtlassianClientProtocol: Sendable {
    func me(_ c: Credentials) async throws -> MeUser
    func myNotifications(_ c: Credentials, after: String?, flat: Bool,
                         readState: ReadState?, cloudID: String?) async throws -> NotificationFeedPage
    func notificationIDs(_ c: Credentials, groupID: String, groupSize: Int,
                         readState: ReadState?, cloudID: String?) async throws -> [String]
    func markAsRead(_ c: Credentials, ids: [String], cloudID: String?) async throws
    func markAsUnread(_ c: Credentials, ids: [String], cloudID: String?) async throws
    func cloudIDs(_ c: Credentials, hostnames: [String]) async throws -> [String: String] // 소문자 hostname → cloudId
    func jiraProjectType(_ c: Credentials, cloudID: String, projectKey: String) async throws -> String
}
```

- `URLSession` 설정: `URLSessionConfiguration.ephemeral`, `timeoutIntervalForRequest = 30`, `httpCookieStorage = nil`, `urlCache = nil`, `waitsForConnectivity = false`
- HTTP 상태 처리: 200~299 → 디코딩 후 `errors`가 비어 있지 않으면 `.graphQL`. 401·403·404 → `.unauthorized`. 429 → `.rateLimited(RetryAfter.parse(...))`. 500 이상 → `.server`. 그 밖 4xx → `.server(status)`
- `collabContextRoutingAri`: `cloudID`가 nil이면 variables에 키를 넣지 않는다
- 토큰과 `Authorization` 헤더는 어떤 로그에도 남기지 않는다

**NotifierCore**

| 영역 | 타입 |
|---|---|
| 모델 | `Account { id: String(accountId), username, name, avatarURL: URL?, hostnameHints: [HostnameHint] }`, `HostnameHint { hostname, cloudID: String? }`, `AppNotification`(2.5), `Product`(11종 enum + `displayName`, `homeURL`), `ReadState`, `Category`, `Engagement`, `ActorKind`, `AccountFeed { account, notifications, hasMore, error: FeedError? }`, `FeedError { badCredentials, badRequest, network, offline, rateLimited(until: Date?), unknown }` |
| 변환 | `NotificationTransformer`(2.5), `ProductInference`(2.6, Jira 조회는 `JiraProjectTypeResolving` 프로토콜로 주입), `ProductDisplayRules`(2.7), `NotificationLinkResolver`(2.5의 URL 규칙 + https만 허용, host 필수, userinfo 금지) |
| 조회 | `FeedPaginator`(2.4의 종료 조건 5개), `AccountFeedFetcher`(범위별 병렬 조회와 병합) |
| 필터·그룹 | `FilterState`, `NotificationFilter`(2.8), `ProductGrouping`, `OrderStabilizer`(2.9) |
| 상태 | `@MainActor @Observable` 클래스: `AccountStore`, `SettingsStore`, `FilterStore`, `NotificationStore`, `NavigationModel`(현재 화면 `Route`, 포커스된 알림 id) |
| 정책 | `NewNotificationDetector`(2.11 + 3.2의 기준선 규칙), `StatusSnapshot { count, hasMore, hasAnyError, isOnline }`와 `StatusPresentation`(2.12의 제목·아이콘 결정), `ShortcutRouter`(2.14 표를 순수 함수로: `(key, modifiers, context) -> ShortcutAction?`), `PollingScheduler` |
| 외부 연결 프로토콜 | `TokenStore`, `NotificationPresenting`, `LinkOpening`, `SoundPlaying`, `LoginItemControlling`, `KeyValueStoring`(UserDefaults 추상화) |

**NotifierPlatform**: `KeychainTokenStore`, `UserNotificationPresenter`, `WorkspaceLinkOpener`, `SystemSoundPlayer`, `LoginItemController`, `GlobalHotKey`, `NetworkMonitor`(`NWPathMonitor`), `WakeObserver`, `StatusItemController`, `PopoverController`, `KeyEventMonitor`

**NotifierUI**: `RootView`(Route 전환), `LoginView`, `NotificationListView`, `AccountSectionView`, `ProductSectionView`, `NotificationRowView`, `FiltersView`, `SettingsView`, `AccountsView`, `ManageAccountView`, `ToolbarView`(하단 도구 줄), `StateViews`(전부 읽음 / 오류 / 로딩)

**Atlarm(실행 타깃)**: `AtlarmMain.swift`(`@main`, `NSApplication.shared.setActivationPolicy(.accessory)`, `run()`), `AppDelegate.swift`(객체 생성과 연결)

### 6.3 상태 흐름

```
PollingScheduler ──(60초 / 깨어남 / 네트워크 복구 / 팝오버 열림 / 수동)──▶ NotificationStore.refresh()
NotificationStore.refresh()
  ├─ 계정마다 병렬: TokenStore에서 토큰 → AccountFeedFetcher → NotificationTransformer → AccountFeed
  ├─ OrderStabilizer로 order 부여
  ├─ NewNotificationDetector → (필터 적용) → NotificationPresenting, SoundPlaying
  └─ feeds 갱신 → SwiftUI 화면, StatusItemController(StatusSnapshot 관찰)
```

- `NotificationStore.feeds`는 필터 적용 전 데이터다. 화면용 `visibleFeeds`는 `FilterStore`를 적용한 계산 속성이다
- 동시에 도는 조회는 1개다. 조회 중에 다른 조회 요청이 오면 무시한다
- 읽음 처리와 조회의 경합: `NotificationStore`에 `generation: Int`를 둔다. 읽음 처리를 시작할 때 1 올린다. 조회는 시작할 때의 `generation`을 기억했다가 끝났을 때 값이 다르면 결과를 버린다(Atlassify의 "진행 중인 조회 취소"와 같은 효과)
- `StatusItemController`는 `withObservationTracking`으로 `store.statusSnapshot`을 읽고, 변경 통지를 받으면 메인 액터에서 다시 그리고 다시 등록한다
- 계정을 하나만 쓰는 Phase 1에서도 `AccountStore.accounts`와 `NotificationStore.feeds`는 처음부터 배열이다. Phase 2에서 저장 형식을 바꾸지 않기 위해서다

### 6.4 저장

| 데이터 | 위치 | 형식 |
|---|---|---|
| API token | Keychain(로그인 keychain, generic password) | `kSecClass = kSecClassGenericPassword`, `kSecAttrService = <bundle id>`, `kSecAttrAccount = username 소문자` |
| 계정 목록(토큰 제외) | `UserDefaults` 키 `accounts.v1` | JSON |
| 설정 | `UserDefaults` 키 `settings.v1` | JSON |
| 필터 | `UserDefaults` 키 `filters.v1` | JSON |
| 알림 목록 | 저장하지 않음 | 시작할 때 조회 |

- `kSecUseDataProtectionKeychain`은 쓰지 않는다. 그 방식은 `keychain-access-groups` entitlement(provisioning profile 필요)가 있어야 해서 ad-hoc 서명 빌드에서 동작하지 않는다
- `kSecAttrAccessible`은 지정하지 않는다. 이 속성은 data protection keychain 항목에만 의미가 있다. 로그인 keychain은 로그인할 때 잠금이 풀린 채로 유지되므로 화면 잠금 중에도 폴링이 토큰을 읽을 수 있다. 사용자가 Keychain Access에서 "잠자기 시 잠금"을 켠 경우에는 읽기가 실패하며, 이때는 8.4대로 그 계정을 BAD_CREDENTIALS로 표시한다
- 계정을 지우면 Keychain 항목도 지운다. "앱 초기화"는 세 `UserDefaults` 키와 이 service의 Keychain 항목 전부를 지운다
- Electron 앱의 토큰은 옮겨 오지 못한다(Electron `safeStorage`로 그 앱 전용으로 암호화되어 있다). 사용자가 토큰을 다시 입력한다

---

## 7. 이름

**Atlarm** (atla + alarm)으로 확정했다(2026-12-09). 저장소 `ones1kk/atlarm`, bundle id `io.github.ones1kk.atlarm`, 실행 타깃 `Atlarm`.

확인한 것(2026-12-09): GitHub 저장소 검색 0건, npm `atlarm` 없음, Homebrew cask `atlarm` 없음, 웹·Mac App Store에서 같은 이름 없음. USPTO·EUIPO 상표 검색은 하지 않았다(**미확인**).

Atlassian 상표 규칙: Atlassian·Jira·Confluence 이름은 "for Jira"처럼 호환 대상을 설명할 때만 쓰고, Atlassian 로고·아이콘은 어디에도 쓰지 않는다. `Atla` 접두어를 직접 막는 조항은 찾지 못했지만 발음이 비슷해 이의 제기 가능성은 남는다.

README와 About 화면에 비제휴 고지를 넣는다(README 참고). Atlassify에서 쿼리와 규칙을 옮겨 왔으므로 `THIRD_PARTY_NOTICES.md`에 Atlassify의 MIT 라이선스 전문과 저작권 표시(`Copyright (c) 2024-2025 Adam Setch`)를 넣는다.

---

## 8. 영역별 설계

### 8.1 진입점과 앱 형태

- `Info.plist`: `LSUIElement = true`(Dock 아이콘 없음), `CFBundleIdentifier`, `CFBundleShortVersionString`, `CFBundleVersion`, `LSMinimumSystemVersion = 14.0`, `NSHumanReadableCopyright`
- SwiftUI `App` 수명 주기를 쓰지 않고 AppKit 진입점을 쓴다. 띄울 `Scene`이 없기 때문이다. 화면은 `NSHostingController`로 올린다
- 번들 없이 실행(`swift run Atlarm`)해도 죽지 않아야 한다: `Bundle.main.bundleIdentifier == nil`이면 `UserNotificationPresenter`와 `LoginItemController`를 아무 일도 하지 않는 구현으로 바꿔 끼운다(`UNUserNotificationCenter.current()`는 번들 없이 호출하면 예외로 종료된다)

### 8.2 상태 아이콘 (`StatusItemController`)

- `NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)`
- 아이콘(SF Symbols): idle `bell`(template), active `bell.badge.fill`(palette 렌더링, 배지에 `controlAccentColor`), offline `bell.slash`(template), error `exclamationmark.triangle`(template). `useUnreadActiveIcon`이 꺼져 있으면 active 대신 idle
- 제목: `StatusPresentation.title(snapshot, settings)`(2.12)
- 왼쪽 클릭: 팝오버 열기/닫기. 오른쪽 클릭 또는 Control+클릭: 메뉴 — Show/Hide, Refresh, Open My Notifications, Reset…, About, Quit(`Cmd+Q`)
- 접근성: `button.setAccessibilityLabel("{앱 이름}, 읽지 않은 알림 {N}개")`

### 8.3 팝오버 (`PopoverController`)

- `NSPopover`, `contentSize = 420 × 560`, `animates = true`
- `behavior`: `keepWindowOnBlur`가 false면 `.transient`, true면 `.applicationDefined`
- 열 때: `NSApp.activate(ignoringOtherApps: true)` → `popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)` → `popover.contentViewController?.view.window?.makeKey()`
- `NSPopoverDelegate`: `popoverDidShow`에서 `KeyEventMonitor` 시작 + 마지막 성공 조회가 60초보다 오래됐으면 `refresh()`. `popoverDidClose`에서 `KeyEventMonitor` 중지 + 포커스된 알림 id 초기화 + 화면을 알림 화면으로 되돌림
- `NSHostingController`는 처음 열 때 만들고 유지한다. P2-14의 메모리 측정에서 목표(60MB)를 넘으면 닫힌 지 60초 뒤 해제하는 것으로 바꾼다
- 공개 인터페이스는 `toggle()`, `show()`, `close()`, `isShown` 네 개만 둔다. `NSPanel`로 바꿀 때 이 파일만 바뀐다

### 8.4 Keychain (`KeychainTokenStore`)

```swift
public protocol TokenStore: Sendable {
    func token(for username: String) throws -> String?
    func setToken(_ token: String, for username: String) throws   // 있으면 SecItemUpdate, 없으면 SecItemAdd
    func deleteToken(for username: String) throws
    func deleteAll() throws
}
```

- 오류는 `KeychainError(status: OSStatus)`로 던진다. `errSecItemNotFound`는 `nil` 반환
- 조회 중 Keychain 오류(`errSecAuthFailed`, `errSecInteractionNotAllowed` 등)는 그 계정의 `FeedError.badCredentials`로 처리한다(Atlassify가 `safeStorage` 오류를 BAD_CREDENTIALS로 처리하는 것과 같다)
- 테스트에서는 `InMemoryTokenStore`를 쓴다. `KeychainTokenStore` 자체는 자동 테스트하지 않고 P1-13의 수동 점검으로 확인한다

### 8.5 다중 계정

- 계정마다 독립으로 조회하고 실패를 격리한다. 한 계정이 실패해도 다른 계정 결과는 표시한다
- 화면 전체 오류는 모든 계정이 같은 오류일 때만 띄운다(2.13)
- 읽음 처리는 계정 단위로 호출한다. "계정 전체 읽음"과 "제품 전체 읽음"은 그 계정(또는 그 계정의 그 제품) 알림만 대상이다
- 계정 식별: 저장·Keychain 키는 username 소문자, API·링크용 식별자는 `Me`가 돌려준 `accountId`

### 8.6 폴링과 백그라운드 동작 (`PollingScheduler`)

```swift
// 의사 코드
while !Task.isCancelled {
    await store.refresh()
    try await sleep(.seconds(60), tolerance: .seconds(5))   // ContinuousClock
}
```

- `ContinuousClock`을 쓴다. 잠자기 시간도 흘러간 것으로 계산되어 깨어나면 바로 다음 조회로 넘어간다
- `tolerance`를 줘서 시스템이 타이머를 묶어 깨울 수 있게 한다
- `sleep`은 주입 가능한 클로저로 둔다(테스트에서 가짜 시계)
- 즉시 조회 계기: `NSWorkspace.didWakeNotification`, `NSWorkspace.sessionDidBecomeActiveNotification`, 화면 잠금 해제(`DistributedNotificationCenter`의 `com.apple.screenIsUnlocked`), `NWPathMonitor`가 unsatisfied → satisfied로 바뀜, 팝오버 열림(60초 경과 시), 수동 새로 고침, 계정·`fetchOnlyUnreadNotifications`·`groupNotificationsByTitle` 변경
- 오프라인이면 조회를 건너뛰고 `isOnline = false`로 둔다
- 재시도(3.2): 네트워크 오류면 30초 뒤 1회. `rateLimited(retryAt)`이면 그 계정은 `retryAt`까지 건너뛴다(`retryAt`이 nil이면 60초). 5xx는 다음 주기까지 기다린다
- 계정 프로필 갱신은 별도 루프로 1시간마다, 그리고 깨어날 때 실행한다
- App Nap: P2-13에서 측정해 결정한다(R11)

### 8.7 시스템 알림 (`UserNotificationPresenter`)

- 권한 요청 시점: 첫 계정 로그인 성공 직후 `requestAuthorization(options: [.alert])`. 앱 시작 시에는 요청하지 않는다
- 내용은 2.11대로. `content.sound = nil`(소리는 앱이 재생), `content.userInfo = ["url": <문자열>]`(1건일 때만), `content.threadIdentifier = <accountId>`
- 식별자: 1건이면 알림 id, 여러 건이면 `"batch-" + UUID`
- 클릭 처리(`UNUserNotificationCenterDelegate.didReceive`): `url`이 있으면 팝오버를 닫고 `LinkOpening.open(url, activate: true)`, 없으면 팝오버를 연다
- 앱이 앞에 있을 때도 보이도록 `willPresent`에서 `[.banner, .list]` 반환
- 권한이 거부된 상태면 설정 화면의 "시스템 알림" 항목 아래에 "macOS 알림 설정에서 허용해야 합니다"와 시스템 설정 열기 버튼을 보여 준다
- 소리(`SystemSoundPlayer`): `NSSound(named: "Glass")`, `volume = notificationVolume / 100`. `/System/Library/Sounds/Glass.aiff`가 이 Mac에 있는 것을 확인함

### 8.8 로그인 시 자동 실행 (`LoginItemController`)

- `SMAppService.mainApp.register()` / `unregister()`
- 설정 화면이 나타날 때마다 `SMAppService.mainApp.status`를 읽어 토글에 반영한다(사용자가 시스템 설정에서 직접 끌 수 있다). `.requiresApproval`이면 "시스템 설정 > 일반 > 로그인 항목에서 허용해야 합니다" 안내
- 저장된 설정값이 아니라 `status`를 기준 값으로 쓴다
- `/Applications` 밖에서 실행 중이면 토글 아래에 "응용 프로그램 폴더로 옮긴 뒤 켜세요" 안내(경로가 바뀌면 등록이 끊긴다)

### 8.9 전역 단축키 (`GlobalHotKey`)

- Carbon `RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(cmdKey | shiftKey), ...)` + `InstallEventHandler`(`kEventClassKeyboard`, `kEventHotKeyPressed`)
- 콜백에서 메인 액터로 넘겨 `PopoverController.toggle()` 호출
- `keyboardShortcutEnabled` 변경 시 등록/해제. 등록 실패(`OSStatus != noErr`, 다른 앱이 이미 쓰는 경우)면 설정 화면에 "다른 앱이 이 단축키를 쓰고 있습니다" 표시

### 8.10 자동 업데이트 → **미룬다**

- 저장소가 비공개인 동안에는 Sparkle의 appcast와 업데이트 파일을 인증 없이 받을 수 없다. 공개 호스팅을 따로 두는 것은 "회사 고유 설정을 넣지 않는다"는 조건과 비용 면에서 맞지 않는다
- Phase 3까지: 새 버전은 GitHub Release에 올리고 사용자가 직접 받아 교체한다. 앱의 About에 현재 버전을 표시한다
- 재검토 조건: (1) 저장소를 공개로 바꾸는 시점, 또는 (2) 사용자가 5명을 넘고 한 달에 2번 이상 릴리스하게 되는 시점 → Sparkle 2(EdDSA 서명 appcast, GitHub Pages나 Release에 게시) 도입. 이때 5.3의 재검토 조건(Xcode 앱 타깃으로 이동)도 같이 본다

### 8.11 서명·배포 전략

공통: Hardened Runtime 켬(`codesign --options runtime`). entitlements는 비운다(Electron 앱에 필요했던 `allow-jit`, `allow-unsigned-executable-memory`, `disable-library-validation`이 전부 필요 없다). App Sandbox는 켜지 않는다(Developer ID 배포에는 필수가 아니다. 재검토 조건: Mac App Store 배포를 하기로 하면).

| | A안: Developer ID + notarization (추천) | B안: 소스 설치 |
|---|---|---|
| 전제 | Apple Developer Program 가입(PRE-3). 개인 계정으로 가입하면 서명 주체가 개인 이름으로 표시된다 | 없음 |
| 받는 사람이 할 일 | zip을 풀어 `/Applications`로 옮기고 실행 | Command Line Tools 설치(`xcode-select --install`), 저장소 접근 권한, `git clone` 후 `./scripts/install.sh` |
| Gatekeeper | 통과 | 자기 Mac에서 빌드한 파일은 격리 속성이 붙지 않아 막히지 않는다 |
| Keychain 확인 창 | 버전이 바뀌어도 안 뜸(서명 주체가 같음) | 업데이트할 때마다 1번 뜸(ad-hoc 서명) |
| 개발자가 아닌 동료 | 가능 | 어렵다 |

결정이 갈리는 지점: 받는 사람 중에 개발 도구를 설치하지 않을 사람이 있는가. 있으면 A안 말고는 방법이 없다. 서명하지 않은 zip을 그냥 나눠 주는 방법은 쓰지 않는다(받는 사람마다 시스템 설정에서 "그래도 열기"를 누르거나 터미널에서 격리 속성을 지워야 한다).

저장소가 비공개인 동안 Release 파일은 저장소 collaborator만 브라우저로 받을 수 있다. 동료를 collaborator로 추가하거나, notarize한 zip을 메신저로 전달한다.

아키텍처: 기본은 arm64만 빌드한다. Intel Mac을 쓰는 동료가 있으면(**미확인**) `swift build -c release --triple x86_64-apple-macosx14.0`으로 따로 빌드해 `lipo -create`로 합친다. `swift build --arch arm64 --arch x86_64` 방식은 Xcode가 있어야 하는 것으로 알고 있으나 **미확인**이다.

### 8.12 테스트 전략

**API 계층 (`AtlassianAPITests`)** — `URLProtocol` stub

- `StubURLProtocol`을 `URLSessionConfiguration.ephemeral.protocolClasses`에 넣은 세션으로 `AtlassianClient`를 만든다
- Swift Testing은 테스트를 병렬로 돌린다. stub 핸들러를 static 변수 하나에 두면 테스트끼리 덮어쓴다. 세션마다 `configuration.httpAdditionalHeaders = ["X-Stub-ID": UUID]`를 넣고, stub은 lock으로 보호한 `[String: Handler]`에서 그 ID로 핸들러를 찾는다
- `URLProtocol` 안에서는 POST 본문이 `request.httpBody`가 아니라 `request.httpBodyStream`으로 들어온다. 스트림을 끝까지 읽어 `Data`로 만드는 `bodyData()` 도우미를 테스트 타깃에 둔다
- 확인할 것:
  - 요청: URL, 메서드, 헤더 4개(2.1), 본문의 `query`가 `GraphQLDocuments` 상수와 같음, `variables`(cloudID가 nil이면 `collabContextRoutingAri` 키 없음, 있으면 `ari:cloud:platform::site/{id}`, `readState`가 nil이면 JSON null)
  - 응답: fixture 디코딩(필드가 null인 경우 포함), `errors`만 있는 200, 401·403·404, 429 + `Retry-After` 세 형식, 500, 깨진 JSON, `URLError(.notConnectedToInternet)`
- fixture는 Phase 0에서 받은 실제 응답을 **익명화해서** `Tests/AtlassianAPITests/Fixtures/`에 둔다(P0-6)

**도메인 (`NotifierCoreTests`)** — `AtlassianClientProtocol`의 가짜 구현(`FakeAtlassianClient`: 호출 기록 + 미리 넣어 둔 응답)

- `FeedPaginator`: 종료 조건 5개 각각, 99개 페이지 뒤에 다음 페이지가 있는 경우, `hasNextPage`가 true여도 빈 페이지에서 멈춤, 999 도달 시 `hasMore`
- `AccountFeedFetcher`: 힌트 0개(범위 없는 조회 1회), 힌트 2개(병렬, 중복 제거, 시간순 정렬)
- `ProductInference`: 2.6 표의 모든 행을 인자화 테스트로
- `ProductDisplayRules`: 2.7 표의 모든 예외
- `NotificationFilter`: 묶음 안 OR, 묶음 사이 AND, 빈 묶음 무시, engagement 판정 3종과 null
- `OrderStabilizer`, `ProductGrouping`(처음 나온 순서, 알파벳순)
- `NotificationStore`: 읽음 처리 낙관적 갱신(제거되는 경우와 남는 경우), cloudId별 분리, 그룹 ID 조회, 일부 묶음 실패 시 그 묶음만 복구, 읽음 처리 중 끝난 조회 결과는 버림
- `NewNotificationDetector`: 첫 조회는 알리지 않음, 둘째 조회부터 새 id만, 필터에 걸리는 것은 제외
- `StatusPresentation`: 2.12의 조합 전부
- `ShortcutRouter`: 2.14 표의 모든 행과 허용 조건
- `PollingScheduler`: 가짜 `sleep`으로 주기, 네트워크 오류 재시도 1회, 429 대기
- `SettingsStore`·`FilterStore`·`AccountStore`: 저장/복원, 알 수 없는 키가 있는 JSON 복원(이전 버전 호환)

**자동화하지 않는 것**: SwiftUI 화면, `NotifierPlatform` 전부. 단계별 수동 점검표(P1-13, P2-14)로 확인한다. 재검토 조건: 화면 회귀가 두 번 발생하면 스냅샷 테스트를 검토한다.

**실제 API 점검**: `scripts/api-spike.sh`를 릴리스 전에 수동으로 돌린다(R1).

---

## 9. 단계별 작업

각 작업의 "완료 조건"이 충족되어야 다음 작업으로 넘어간다. 커밋·push는 사용자가 지시할 때만 한다.

### Phase 0 — API 확인

| ID | 작업 | 산출물 | 완료 조건 |
|---|---|---|---|
| P0-1 | (사용자) 이름 확정(PRE-2), GitHub에 비공개 저장소 생성, 로컬에 clone. 이 저장소의 `git config user.email`이 회사 주소가 아닌지 확인 | 빈 저장소 | clone 완료 |
| P0-2 | `scripts/api-spike.sh` 작성. 아래 "스크립트 명세"대로 | `scripts/api-spike.sh`, `.gitignore`에 `spike-output/` | `bash -n scripts/api-spike.sh` 통과 |
| P0-3 | (사용자) scope 없는 API token을 발급해 스크립트 실행 | `spike-output/classic/*.json`, `*.headers` | 아래 G1, G3, G5 판정 기록 |
| P0-4 | (사용자) scope 있는 API token(`read:account`, `read:jira-work`)을 발급해 스크립트 실행 | `spike-output/scoped/*` | G2 판정 기록 |
| P0-5 | (사용자) `--write` 옵션으로 읽음 → 읽지 않음 왕복 실행 | `spike-output/classic/mark-*.json` | G4 판정 기록 |
| P0-6 | 응답을 익명화해 fixture로 만든다. 규칙은 아래 "익명화 규칙" | `Tests/AtlassianAPITests/Fixtures/{me,my-notifications-page1,my-notifications-empty,group,mark-as-read,cloud-ids,jira-project,graphql-errors}.json` | fixture에서 `grep -E -i '<회사 도메인>\|@'` 결과가 `example` 값뿐 |
| P0-7 | 결과 정리 | `docs/api-spike-result.md`: G1~G5 판정, 응답 헤더 중 한도 관련 헤더 이름, `content.type` 값 목록, `analyticsAttributes` key 목록, message 언어 | 문서에 다섯 판정이 모두 "통과/실패/해당 없음"으로 적혀 있음 |
| P0-8 | (선택) 지금 쓰는 Electron 앱의 버전 확인: 앱 번들의 `Info.plist`에서 `CFBundleShortVersionString` | `docs/api-spike-result.md`에 한 줄 | — |

**스크립트 명세 (`scripts/api-spike.sh`)**

- 입력: 환경 변수 `ATL_USER`(이메일), `ATL_TOKEN`, 선택 `ATL_HOST`(예: `your-domain.atlassian.net`), 인자 `--out <디렉터리>`, `--write`
- 토큰이 프로세스 목록에 보이지 않게 한다: `printf 'user = "%s:%s"\n' "$ATL_USER" "$ATL_TOKEN" | curl -sS -K - ...` 형태로 넘긴다. `set -x`를 쓰지 않는다
- 공통 curl 옵션: `-X POST https://home.atlassian.com/gateway/api/graphql -H 'Accept: application/json' -H 'Content-Type: application/json' -H 'Cache-Control: no-cache' -D <단계>.headers -o <단계>.json -w '%{http_code} %{time_total}\n'`
- 본문은 `jq -n --arg q "$QUERY" --argjson v "$VARS" '{query:$q, variables:$v}'`로 만든다. `$QUERY`는 부록 A의 문자열
- 단계:
  1. `Me`
  2. `MyNotifications` — `{"first":5,"flat":false,"readState":"unread"}`
  3. `MyNotifications` — `{"first":5,"flat":false,"readState":null}`
  4. `MyNotifications` — `{"first":100,"flat":true,"readState":null}`, 이어서 응답의 `endCursor`로 한 번 더(페이지네이션 확인)
  5. `ATL_HOST`가 있으면 `RetrieveCloudIDsForHostnames` — `{"hostNames":["$ATL_HOST"]}` → cloudId → 3번을 `"collabContextRoutingAri":"ari:cloud:platform::site/<cloudId>"`를 넣어 다시 호출
  6. `ATL_HOST`가 있으면 3번을 `https://$ATL_HOST/gateway/api/graphql`로도 호출
  7. 3번 응답에 `groupSize > 1`인 항목이 있으면 `RetrieveNotificationsByGroupId`
  8. 3번 응답에 Jira 알림이 있고 cloudId를 얻었으면 Jira REST project 호출
  9. `--write`일 때만: 2번 응답의 첫 알림 id로 `MarkAsRead` → 2번 재호출로 빠졌는지 확인 → `MarkAsUnread` → 2번 재호출로 돌아왔는지 확인. 실제 알림 상태를 잠깐 바꾸는 호출이므로 실행 전에 대상 알림의 message를 출력하고 `y` 입력을 받는다
- 마지막에 요약 출력: 단계별 HTTP 상태, 걸린 시간, `errors` 유무, 3번과 5번 각각의 가장 최근 `timestamp`

**판정 기준**

| ID | 질문 | 통과 조건 | 실패하면 |
|---|---|---|---|
| G1 | scope 없는 토큰으로 조회가 되는가 (PRE-1, R3) | 1~3번이 HTTP 200이고 `errors`가 없고 `data.me.user.accountId`가 있다 | **중단.** 사용자에게 보고하고 인증 경로를 다시 조사한다 |
| G2 | scope 있는 토큰으로도 되는가 (R4) | 같은 조건 | 로그인 화면 안내를 "scope 없는 API token을 만드세요"로 한다. 통과하면 "scope 있는 토큰(`read:account`, `read:jira-work`) 권장"으로 한다 |
| G3 | 범위 없는 조회가 최신 알림을 주는가 (R7) | 3번의 가장 최근 `timestamp`가 웹 `https://home.atlassian.com/notifications`의 최신 알림 시각과 같다 | 5번 결과가 최신이면: P1-14(호스트명 힌트)를 Phase 1에 넣는다. 5번도 최신이 아니면 **중단**하고 보고한다 |
| G4 | 읽음·읽지 않음 처리가 되는가 | 9번에서 두 뮤테이션이 HTTP 200이고 `errors`가 없고, 재조회 결과가 기대대로다 | **중단.** 뮤테이션 응답을 붙여 보고한다 |
| G5 | 한도·언어 정보 수집 (R6, R8) | 응답 헤더 전체, message 문자열의 언어, `content.type` 값들을 기록했다 | 판정 없음. message가 영어가 아니면 P2-2에 선행 조사 작업을 추가한다 |

**익명화 규칙 (P0-6)**: 사이트 호스트명 → `example.atlassian.net`. cloudId·accountId·notificationId·groupId → 같은 길이의 고정 가짜 값(같은 원본은 같은 가짜 값으로). `displayName`·`name` → `User A`, `User B`…. 이메일 → `user@example.com`. `avatarURL`·`iconUrl`·`picture` → `https://example.com/avatar.png`. `title`·`message`의 고유 명사(프로젝트명, 이슈 제목, 이슈 키) → `PROJ-1`, `Sample issue title` 등. `bodyItems[].document.data` → `"{}"`. `analyticsAttributes`의 key와 `registrationProduct`·`subProduct` 값은 그대로 둔다(추론 테스트에 필요).

### Phase 1 — MVP (계정 1개, 목록, 링크 열기, 읽음 처리, 시스템 알림)

고정값: `flat = false`, `readState = unread`, 제품 묶기 없음, 필터 없음, 설정 화면 없음. 설정값은 2.15의 기본값(3.2의 변경 반영)을 상수로 쓴다.

| ID | 작업 | 산출물 | 완료 조건 |
|---|---|---|---|
| P1-1 | 패키지 뼈대. 6.1의 타깃 5개 + 테스트 타깃 2개, 타깃마다 빈 파일 하나. `README.md`(7장의 문구), `THIRD_PARTY_NOTICES.md`, `.gitignore`(`.build/`, `dist/`, `spike-output/`, `.DS_Store`) | `Package.swift` 외 | `swift build`, `swift test` 성공 |
| P1-2 | `AtlassianAPI` 전체(6.2). `jiraProjectType`도 구현한다(호출은 Phase 2) | `Sources/AtlassianAPI/*`, `Tests/AtlassianAPITests/*` | 8.12 "API 계층"의 확인 항목이 모두 테스트로 있고 통과 |
| P1-3 | 모델, `NotificationTransformer`, `ProductInference`(Jira 조회가 필요한 경우는 일단 jira 반환. `JiraProjectTypeResolving` 주입 자리는 만들어 둔다), `ProductDisplayRules`, `NotificationLinkResolver` | `Sources/NotifierCore/Models/*`, `Transform/*` | 2.5~2.7 표의 모든 행에 대한 테스트 통과 |
| P1-4 | `FeedPaginator`, `AccountFeedFetcher`(힌트 병합 포함) | `Sources/NotifierCore/Feed/*` | 8.12의 해당 테스트 통과 |
| P1-5 | `TokenStore` 프로토콜, `InMemoryTokenStore`(테스트 타깃), `KeychainTokenStore`, `KeyValueStoring`, `AccountStore`(추가·삭제·갱신·중복 검사·저장) | `Sources/NotifierCore/Stores/AccountStore.swift`, `Sources/NotifierPlatform/KeychainTokenStore.swift` | `AccountStore` 테스트 통과. 로그인 검증이 `accountId` 없으면 실패하는 테스트 포함 |
| P1-6 | `NotificationStore`: `refresh()`, `markRead(_:)`, `markUnread(_:)`(2.10 + 3.2), `generation` 경합 처리, `OrderStabilizer`, `NewNotificationDetector`, `StatusSnapshot`, `StatusPresentation` | `Sources/NotifierCore/Stores/NotificationStore.swift` 외 | 8.12의 해당 테스트 통과 |
| P1-7 | `PollingScheduler`, `NetworkMonitor`, `WakeObserver` | `Sources/NotifierCore/Polling/*`, `Sources/NotifierPlatform/{NetworkMonitor,WakeObserver}.swift` | 스케줄러 테스트 통과 |
| P1-8 | 앱 껍데기: `AtlarmMain`, `AppDelegate`, `StatusItemController`(8.2. 오른쪽 클릭 메뉴는 Quit만), `PopoverController`(8.3. `behavior`는 `.transient` 고정) | `Sources/Atlarm/*`, `Sources/NotifierPlatform/{StatusItemController,PopoverController}.swift` | `swift run Atlarm`로 메뉴 막대에 종 아이콘이 뜨고 클릭하면 빈 팝오버가 열린다 |
| P1-9 | 화면: `RootView`, `LoginView`(이메일, 토큰, "토큰 만들기" 버튼 → 2.16의 URL, 오류 문구, G2 결과에 따른 안내 문구), `NotificationListView`, `NotificationRowView`(아바타, message, 상대 시간, 본문 줄, 꼬리 줄, 그룹 줄, 읽음 버튼, 실패 표시), `StateViews`(로딩, 전부 읽음, 오류 5종), `ToolbarView`(개수 → My Notifications 열기, 새로 고침, 종료) | `Sources/NotifierUI/*` | 로그인 후 실제 알림 목록이 웹 화면과 같은 순서로 보인다 |
| P1-10 | 링크 열기: `WorkspaceLinkOpener`(`NSWorkspace.OpenConfiguration.activates = true`). 행 클릭 → 읽음 처리(`markAsReadOnOpen`) + URL 열기. 읽음 버튼 → 350ms 퇴장 애니메이션 후 제거 | `Sources/NotifierPlatform/WorkspaceLinkOpener.swift` | 행을 클릭하면 브라우저가 열리고 목록에서 빠지며 웹에서도 읽음으로 바뀐다 |
| P1-11 | `UserNotificationPresenter`(8.7), 권한 요청, 클릭 처리. 소리는 Phase 2 | `Sources/NotifierPlatform/UserNotificationPresenter.swift` | 다른 계정으로 자신을 멘션해 60초 안에 배너가 뜨고, 배너를 클릭하면 해당 페이지가 열린다 |
| P1-12 | 번들 스크립트. `scripts/bundle.sh [debug\|release]`: `swift build -c <구성>` → `dist/Atlarm.app/Contents/{MacOS,Resources}` 생성 → 실행 파일·`Info.plist`·`AppIcon.icns`·`Resources/*` 복사 → `codesign --force --options runtime --entitlements Support/Atlarm.entitlements --sign "${CODESIGN_IDENTITY:--}" dist/Atlarm.app`. `scripts/run-dev.sh`: 실행 중인 앱 종료 → `bundle.sh debug` → `open dist/Atlarm.app`. 아이콘은 1024px PNG 한 장에서 `sips` + `iconutil`로 만든다 | `scripts/bundle.sh`, `scripts/run-dev.sh`, `Support/*` | `codesign --verify --deep --strict dist/Atlarm.app` 성공. `open dist/Atlarm.app`로 실행했을 때 Dock 아이콘이 없다 |
| P1-13 | Phase 1 점검(수동). 점검표: (1) 잘못된 토큰 → 오류 문구 (2) 로그인 → 목록 표시 (3) 메뉴 막대 개수 = 목록 개수 (4) 행 클릭 (5) 읽음 버튼 (6) 그룹 알림 읽음 → 웹에서 그룹 전체가 읽음 (7) Wi-Fi 끔 → offline 아이콘, 켬 → 자동 복구 (8) 덮개를 닫았다 열면 바로 조회 (9) 앱 재시작 후 토큰 재입력 없이 조회, 시작 직후 배너 없음 (10) Keychain Access에서 항목 삭제 → BAD_CREDENTIALS 화면 (11) 팝오버에서 키 입력·포커스 이상 없음 (12) `ps -o rss= -p <pid>` 기록 | `docs/phase1-check.md` | 12개 항목 결과 기록. (11)이 실패하면 5.2의 재검토 조건 적용 |
| P1-14 | **G3가 실패했을 때만.** 로그인 화면에 선택 입력 "사이트 호스트명" 추가 → 2.16의 힌트 추가 규칙으로 cloudId 확인 → 계정에 저장 | `LoginView`, `AccountStore` | 힌트를 넣은 뒤 목록이 웹 화면의 최신 알림과 같다 |
| P1-15 | 버전 관리(P3-1을 앞당김): git tag `vX.Y.Z`(SemVer)가 기준이다. `bundle.sh`가 `git describe --tags`로 `CFBundleShortVersionString`, 커밋 수로 `CFBundleVersion`을 `Info.plist`에 넣는다. tag가 없으면 `0.0.0-dev`. `CHANGELOG.md`([Keep a Changelog](https://keepachangelog.com/) 형식, `## [Unreleased]` + 버전별 Added/Changed/Fixed) 시작 | `Info.plist`, About 화면, `CHANGELOG.md` | tag `v0.1.0`에서 빌드한 앱의 About에 `0.1.0`이 보인다 |
| P1-16 | DMG 생성: `scripts/make-dmg.sh <버전>` → `dist/Atlarm-<버전>.dmg`. `hdiutil create -format UDZO`, 안에 `Atlarm.app`과 `/Applications` 심볼릭 링크(끌어다 놓기 설치). 서드파티 도구 없이 macOS 기본 도구만 쓴다 | `scripts/make-dmg.sh` | DMG를 열면 앱과 Applications 바로가기가 보이고, 끌어다 놓아 설치한 앱이 실행된다 |

### Phase 2 — Atlassify 동등

| ID | 작업 | 완료 조건 |
|---|---|---|
| P2-1 | `SettingsStore`(2.15에서 3.2로 없앤 항목 제외), `SettingsView`(Appearance / Notifications / Menu Bar / System / Keyboard Shortcuts 목록 / 초기화 / 버전). Phase 1의 상수를 설정값으로 교체. `fetchOnlyUnreadNotifications`·`groupNotificationsByTitle` 변경 시 즉시 조회 | 설정을 바꾸고 재시작해도 유지된다. 초기화 후 기본값으로 돌아간다 |
| P2-2 | `FilterStore`, `NotificationFilter`, `FiltersView`(묶음 5개, 값별 개수, Clear Filters). 도구 줄의 필터 버튼에 적용 중 표시. **선행 조건:** G5에서 message가 영어가 아니었다면, 먼저 `docs/api-spike-result.md`의 `content.type`·`analyticsAttributes` 값으로 engagement를 판정할 수 있는지 조사해 결과를 그 문서에 적고, 가능하면 그 규칙을 문자열 규칙보다 먼저 적용한다. 불가능하면 engagement 필터 묶음에 "영어 알림에서만 동작" 안내를 붙인다 | 2.8의 테스트 통과. 필터를 바꿔도 네트워크 호출이 없다(가짜 클라이언트 호출 기록으로 확인). 메뉴 막대 개수가 필터 결과와 같다 |
| P2-3 | 그룹핑 화면: `AccountSectionView`(머리줄, 2.16), `ProductSectionView`, 제품 묶기·알파벳순, 계정 전체 읽음(확인 대화상자), 제품 전체 읽음, 접기/펴기, `showAccountHeader`. 도구 줄에 토글 3개(읽지 않은 것만, 제품 묶기, 제목 묶기) | 2.9의 테스트 통과. 계정 전체 읽음 후 웹에서도 전부 읽음 |
| P2-4 | 다중 계정: `AccountsView`(목록, 프로필 열기, 새로 고침, 로그아웃, 추가), `ManageAccountView`(호스트명 힌트 추가·삭제, 토큰 교체), 계정 프로필 1시간 갱신. P1-14를 하지 않았다면 힌트 저장·범위 조회 연결도 여기서 | 계정 2개로 로그인해 각자의 알림이 계정별로 보인다. 한 계정의 토큰을 틀리게 바꾸면 그 계정만 오류로 표시된다 |
| P2-5 | Jira 프로젝트 종류 조회(2.6): `JiraProjectTypeResolver`(호스트명 → cloudId 캐시, 프로젝트 키 → 종류 캐시. 둘 다 계정별, 메모리에만, 진행 중인 요청 공유) | 같은 프로젝트의 알림 10개를 변환할 때 REST 호출이 1번(가짜 클라이언트 호출 기록) |
| P2-6 | 키보드: `ShortcutRouter`, `KeyEventMonitor`(`NSEvent.addLocalMonitorForEvents(matching: .keyDown)`. 팝오버가 열려 있을 때만. first responder가 `NSText`이거나 Cmd·Ctrl·Option이 눌려 있으면 통과시킴), 목록 포커스 이동과 스크롤 | 2.14 표의 모든 행을 실제 앱에서 확인 |
| P2-7 | `GlobalHotKey`(8.9) + 설정 연결 | 다른 앱이 앞에 있을 때 `Cmd+Shift+G`로 열리고 닫힌다. 설정을 끄면 반응하지 않는다 |
| P2-8 | `LoginItemController`(8.8) + 설정 연결 | `/Applications`에 설치한 상태에서 켜고 재로그인하면 자동 실행된다. 시스템 설정에서 끄면 앱의 토글도 꺼져 보인다 |
| P2-9 | 상태 아이콘 변형 4종, `showNotificationsCountInTray`, `useUnreadActiveIcon`, 오른쪽 클릭 메뉴 전체(8.2), 앱 초기화(확인 대화상자 → 6.4의 초기화) | 2.12의 테스트 통과. 오른쪽 클릭과 Control+클릭 모두 메뉴가 뜬다 |
| P2-10 | `SystemSoundPlayer` + 음량, `openLinks`(뒤에서 열기: `activates = false`), `keepWindowOnBlur`, `theme`(`NSApp.appearance`) | 각 설정을 바꿨을 때 동작이 바뀐다 |
| P2-11 | `delayNotificationState`(2.10), 읽음 처리 실패 표시(행의 경고 아이콘과 설명, 다음 성공 조회 때 없는 알림의 실패 기록 정리) | 네트워크를 끊고 읽음 처리 → 행이 복구되고 경고 표시. 다시 연결 후 재시도 → 성공하면 경고가 사라진다 |
| P2-12 | 지역화: `Support/Resources/en.lproj/Localizable.strings`, `ko.lproj/Localizable.strings`. 화면 문자열을 전부 `String(localized:)`로. `bundle.sh`가 `.lproj`를 복사 | 시스템 언어를 한국어·영어로 바꿔 모든 화면 확인. 빠진 키 없음 |
| P2-13 | 한도·절전: 429 처리(8.6)를 화면에 표시("잠시 후 다시 시도합니다"). App Nap 측정 — 팝오버를 닫고 1시간 동안 조회 시작 시각을 `os.Logger`로 남겨 간격을 본다. 최대 간격이 120초를 넘으면 `ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "notification polling")`을 `PollingScheduler` 수명 동안 잡는다. 넘지 않으면 적용하지 않고 측정값만 `docs/phase2-check.md`에 적는다 | 측정값과 결정이 문서에 있다 |
| P2-14 | 동등성 점검: 2장의 2.4~2.16을 항목별로 실제 앱에서 확인. 메모리 측정 — 계정 1개, 알림 100개 이상, 팝오버를 열었다 닫고 10분 뒤 `ps -o rss= -p <pid>`와 `footprint <pid>`. 60MB를 넘으면 8.3의 "닫힌 뒤 해제" 적용 후 재측정 | `docs/phase2-check.md`에 항목별 결과와 측정값. Electron 앱의 같은 조건 측정값과 나란히 적는다 |

### Phase 3 — 배포

| ID | 작업 | 완료 조건 |
|---|---|---|
| P3-0 | (사용자) A안/B안 결정(8.11). A안이면 Apple Developer Program 가입, "Developer ID Application" 인증서 발급, `xcrun notarytool store-credentials <프로필 이름>` 실행 | `security find-identity -v -p codesigning`에 Developer ID가 보인다 |
| P3-1 | P1-15로 옮겼다. 여기서는 릴리스 절차를 `docs/RELEASING.md`로 정리한다: `CHANGELOG.md`의 Unreleased를 새 버전으로 옮김 → 커밋 → tag push | 문서대로 `v0.1.1`을 한 번 릴리스해 본다 |
| P3-2 | (A안) `scripts/release.sh`: `bundle.sh release` → `codesign --force --options runtime --timestamp --entitlements Support/Atlarm.entitlements --sign "$DEVELOPER_ID" dist/Atlarm.app` → `ditto -c -k --keepParent dist/Atlarm.app dist/Atlarm.zip` → `xcrun notarytool submit dist/Atlarm.zip --keychain-profile "$NOTARY_PROFILE" --wait` → `xcrun stapler staple dist/Atlarm.app` → zip을 다시 만들어 `dist/Atlarm-<버전>.zip` | `spctl --assess --type execute -vv dist/Atlarm.app`가 `accepted`, `source=Notarized Developer ID`. 다른 Mac에서 브라우저로 받아 경고 없이 실행된다 |
| P3-3 | (B안, A안이어도 개발자용으로 유지) `scripts/install.sh`: `bundle.sh release` → 실행 중인 앱 종료 → `/Applications/Atlarm.app` 교체 → 실행 | 깨끗한 clone에서 `./scripts/install.sh` 한 번으로 설치·실행된다 |
| P3-4 | `docs/INSTALL.md`(한국어): 설치, API token 발급(G2 결과 반영, 만료일 설정 안내), 첫 로그인, 알림 권한, 로그인 시 자동 실행, 업데이트 방법, 삭제 방법(앱, `defaults delete <bundle id>`, Keychain 항목) | 동료 1명이 문서만 보고 설치와 로그인을 끝낸다 |
| P3-5 | 이전 안내를 `docs/INSTALL.md`에 추가: 기존 Electron 앱 종료 → 시스템 설정의 로그인 항목에서 제거 → 새 앱 설치 → 토큰 새로 입력(기존 앱의 토큰은 옮길 수 없음) → 기존 앱 삭제. 두 앱을 같이 켜 두면 알림이 두 번 뜨고 API 한도를 같이 쓴다는 점 명시 | 문서에 다섯 단계가 있다 |
| P3-6 | 첫 릴리스: tag, GitHub Release 생성, DMG 첨부(A안이면 zip 대신 공증한 DMG)(웹 화면에서 올리거나 `brew install gh` 후 `gh release create`). 릴리스 전에 `scripts/api-spike.sh` 실행 | Release 페이지에 파일이 있고, collaborator 계정으로 내려받아 실행된다 |
| P3-7 | GitHub Actions 릴리스 자동화(필수로 바꿈): `v*` tag push → `macos` 러너에서 `swift test` → `bundle.sh release` → (A안이면 서명·공증) → `make-dmg.sh` → `CHANGELOG.md`에서 해당 버전 부분을 뽑아 본문으로 GitHub Release 생성, DMG 첨부. PR에는 `swift build`·`swift test`만. 공개 저장소라 러너 비용은 없다(공개 저장소 무료 여부는 실행 전 확인) | tag push 한 번으로 Release 페이지에 DMG와 릴리스 노트가 생긴다 |
| P3-8 | 8.10의 재검토 조건을 `README.md`의 "Roadmap"에 적어 둔다 | 문서에 조건이 있다 |

---

## 10. 미확인 사항 모음

| # | 내용 | 언제 확인되는가 |
|---|---|---|
| U1 | API token으로 notifications GraphQL이 지금도 동작하는지(PRE-1), "2026-10-31" 이야기의 출처(R3). community.atlassian.com 원문은 보지 못했다 | P0-3 (G1) |
| U2 | scope 있는 토큰 지원 여부(R4) | P0-4 (G2) |
| U3 | 사용자의 테넌트가 `collabContextRoutingAri` 없이 최신 알림을 주는지(R7) | P0-3 (G3) |
| U4 | 알림 message가 계정 언어에 따라 번역되어 오는지(R8) | P0-3 (G5) |
| U5 | 쿼리별 한도 비용, 응답의 한도 관련 헤더(R6) | P0-3 (G5) |
| U6 | 기존 포크가 upstream의 어느 버전 기준이고 어떤 전용 기능이 있는지(R13) | P0-8, 사용자 확인 |
| U7 | 동료들의 macOS 버전 분포와 Intel Mac 유무(5.1, 8.11) | 사용자 확인. Phase 3 전 |
| U8 | 받는 사람 중 개발 도구를 설치하지 않을 사람이 있는지(8.11) | 사용자 확인. P3-0 |
| U9 | `MenuBarExtra`에 창을 코드로 여닫는 API가 macOS 15 SDK 이후에 추가됐는지(5.2) | 재검토 조건이 생기면 |
| U10 | App Nap이 이 앱의 폴링을 실제로 얼마나 늦추는지(R11) | P2-13 |
| U11 | `entity.iconUrl`(사이트 도메인의 이슈 유형 아이콘 등)을 인증 없이 받을 수 있는지. 못 받으면 제품 기호로 대체한다 | P1-9 |
| U12 | 이름 후보의 상표·기존 앱 중복(R14) | 사용자 판단 |
| U13 | `swift build`로 다중 아키텍처 빌드가 Command Line Tools만으로 되는지(8.11) | U7에서 Intel Mac이 있을 때만 |
| U14 | 메모리 목표 60MB는 측정 전 추정치다 | P1-13, P2-14 |

---

## 부록 A. GraphQL 문서 전문 (그대로 옮길 것)

출처: `src/renderer/utils/api/client.graphql`과 codegen 결과 `src/renderer/utils/api/graphql/generated/graphql.ts`. 아래는 실제로 전송되는 형태(operation + 필요한 fragment를 한 문자열로)다. 들여쓰기·줄바꿈은 의미가 없지만 필드와 인자는 한 글자도 바꾸지 않는다.

### A.1 조회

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

variables: 없음(`{}` 또는 키 생략).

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

variables 예: `{"first": 100, "after": null, "flat": false, "readState": "unread", "collabContextRoutingAri": "ari:cloud:platform::site/<cloudId>"}`. `after`와 `collabContextRoutingAri`는 값이 없으면 키를 생략한다. `readState`는 전체 조회일 때 `null`.

`bodyItems`를 빼지 말 것. 원본 `client.graphql`의 주석: 이 필드를 넣어야 Confluence "shared a page with you" 알림이 결과에서 누락되지 않고, Confluence "Live Document" 알림의 `content.url`과 `entity.url`이 채워진다(이유는 원작자도 모른다고 적어 둠).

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

variables: `{"groupId": "<groupId>", "first": <groupSize>, "readState": "unread" 또는 null, "collabContextRoutingAri": ...}`.

```graphql
query RetrieveCloudIDsForHostnames($hostNames: [String!]!) {
  tenantContexts(hostNames: $hostNames) {
    cloudId
    hostName
  }
}
```

variables: `{"hostNames": ["your-domain.atlassian.net"]}`.

### A.2 변경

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

variables: `{"notificationIDs": ["<id>", ...], "collabContextRoutingAri": ...}`. 변수 이름은 `notificationIDs`(끝이 대문자 `IDs`)이고 인자 이름은 `ids`다.

### A.3 Jira REST

```
GET https://api.atlassian.com/ex/jira/{cloudId}/rest/api/3/project/{projectKey}
```

응답에서 `projectTypeKey`만 쓴다.

### A.4 Atlassify가 정의만 하고 쓰지 않는 문서 (옮기지 않음. 참고용)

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

쓰지 않는 이유(소스 주석): 그룹 단위 뮤테이션은 제품에 따라 동작이 다르고, GraphQL 프로젝트 종류 조회는 scope·권한 문제가 있어 REST를 쓴다.

### A.5 응답 형태와 null 가능 여부

codegen 타입 기준. `?`는 null 가능.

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
          timestamp: String            // ISO 8601. 소수 초가 있는 형식과 없는 형식 둘 다 해석할 것
          readState: "read" | "unread"
          category: "direct" | "watching"
          content {
            type: String
            message: String
            url: String?
            bodyItems: [ ... ]?        // 디코딩하지 않음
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
  data.notifications? { markNotificationsByIdsAsRead / markNotificationsByIdsAsUnread }   // 반환값은 쓰지 않음. HTTP 200이고 errors가 없으면 성공

RetrieveCloudIDsForHostnames:
  data.tenantContexts: [ { cloudId: String?, hostName: String? }? ]?

공통:
  errors: [ { message: String, ... } ]?       // 있으면 실패로 처리
  extensions.notifications.response_info.responseSize: Int   // 타입에만 있고 쓰지 않음
```

`readState`와 `category`에 모르는 값이 오면 디코딩 실패로 처리하지 말고 각각 `unread`, `direct`로 본다(R1).

---

## 부록 B. 조사에 쓴 출처

| 출처 | 확인한 내용 |
|---|---|
| Atlassify 소스(위 commit) | 2장, 부록 A 전부 |
| https://github.com/setchy/atlassify/issues/3207 | `collabContextRoutingAri` 경위(R1, R7) |
| https://github.com/setchy/atlassify/issues/2837, https://github.com/setchy/atlassify/pull/2818 | scope 토큰 지원이 막혀 있다는 기록(R4) |
| https://github.com/setchy/atlassify/issues/1077 | notifications API의 제약 목록(R1, R2) |
| https://developer.atlassian.com/platform/atlassian-graphql-api/graphql/ | 엔드포인트 안내, 비용 기반 한도(분당 10,000 points), 429와 RETRY-AFTER, 5xx 재시도 금지(R6) |
| https://developer.atlassian.com/changelog/ (2026-12-09 조회) | 2026-12-04 공지 "API tokens will be revoked after 90 days of inactivity"(2027-03-01 시행). API token의 GraphQL 사용 중단 공지는 없음(R3, R5) |
| https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/ | 토큰 만료 1~365일, scope 토큰은 `api.atlassian.com` 경유, scope 없는 토큰의 종료 날짜 없음(R4, R5) |
| https://community.developer.atlassian.com/t/api-tokens-without-scopes-are-being-deprecated/92510 | scope 없는 토큰 종료 일정에 대한 공식 답변 없음(R3) |
| community.atlassian.com | **조회 실패(HTTP 429).** R3의 원문을 확인하지 못함 |
