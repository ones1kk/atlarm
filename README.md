[English](README.en.md) | 한국어

# Atlarm

Jira·Confluence 알림을 보여 주는 macOS 메뉴 막대 앱이다.

> **상태:** 초기 개발 단계(early development). 계정 하나로는 쓸 수 있지만 아직 빠진 기능과 설정이 많고,
> 동작이 바뀔 수 있다.

Atlarm은 Atlassian Cloud 알림(Jira, Confluence)을 macOS 메뉴 막대에 보여 준다.
Electron 기반 알림 앱을 대신할 가벼운 네이티브(Swift/SwiftUI) 앱이며,
첫 목표는 [Atlassify](https://github.com/setchy/atlassify)와 같은 기능을 갖추는 것이다.

## 기능

지금 되는 것:

- 메뉴 막대에 읽지 않은 알림 개수 표시
- 알림 목록: 보낸 사람, 메시지, 시간, 제품, 그룹 알림 요약
- 알림을 누르면 브라우저에서 열고 읽음으로 표시. 행마다 읽음 버튼
- 60초마다 새 알림 확인. 잠자기에서 깨어날 때, 화면 잠금을 풀 때, 네트워크가 돌아올 때 바로 확인
- 새 알림이 오면 macOS 알림 표시
- Atlassian 사이트 주소(`your-site.atlassian.net`), 계정 이메일, API token으로 로그인. 토큰은 macOS 키체인에 저장
- 한국어·영어 화면

계획 중인 것:

- 읽은 알림도 함께 보기와 읽지 않음으로 되돌리기
- 필터(제품, 분류, 읽음 상태, 보낸 사람, 멘션·댓글·반응)
- 설정 화면, 제품별 묶기
- 여러 계정
- 전역 단축키, 로그인할 때 자동 실행, 알림 소리

변경 내역은 [CHANGELOG.md](CHANGELOG.md)에 있다.

## 요구 사항

- macOS 14 이상
- Atlassian Cloud 계정과 [API token](https://id.atlassian.com/manage-profile/security/api-tokens)
- 알림을 받을 Atlassian 사이트 주소(예: `your-site.atlassian.net`)

## 설치

DMG로 설치하는 방법, Gatekeeper 경고 처리(아직 공증을 받지 않았다), API token 만들기, 첫 로그인,
삭제 방법은 [docs/INSTALL.md](docs/INSTALL.md)에 있다.

## 소스에서 빌드

Xcode Command Line Tools(`xcode-select --install`)가 필요하다. Xcode는 없어도 된다.

```sh
git clone https://github.com/ones1kk/atlarm.git
cd atlarm

swift build                     # 빌드
swift test                      # 테스트
./scripts/bundle.sh release     # dist/Atlarm.app
./scripts/make-dmg.sh           # dist/Atlarm-<버전>.dmg
```

`./scripts/run-dev.sh`는 디버그 번들을 다시 빌드하고 앱을 새로 띄운다. 버전은 git tag(`vX.Y.Z`)에서 가져온다.
스크립트별 설명은 [scripts/README.md](scripts/README.md)(영어)에 있다.

자기 Mac에서 빌드한 앱에는 격리 속성이 붙지 않아 Gatekeeper 경고 없이 열린다. `dist/Atlarm.app`을
`/Applications`로 복사하면 설치가 끝난다.

## 개발

설계와 로드맵은 [docs/plan.md](docs/plan.md)(영어), Phase 1 수동 점검표는
[docs/phase1-check.md](docs/phase1-check.md)(영어)에 있다.

## 감사의 말

알림 API 사용 방식은 [Atlassify](https://github.com/setchy/atlassify)(MIT)를 참고했다.
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고한다.

## 고지

Atlarm은 독립적인 오픈 소스 프로젝트이며 Atlassian과 제휴하거나 Atlassian의 보증·후원을 받지 않는다.
Atlassian, Jira, Confluence는 Atlassian Pty Ltd의 상표이며, 여기서는 호환 대상을 설명하기 위해서만 사용한다.

## 라이선스

[MIT](LICENSE)
