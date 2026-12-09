# 변경 기록

이 프로젝트의 주요 변경 사항을 적는다. 형식은 [Keep a Changelog](https://keepachangelog.com/ko/1.1.0/)를,
버전은 [Semantic Versioning](https://semver.org/lang/ko/)을 따른다.
영어판: [CHANGELOG.en.md](CHANGELOG.en.md)

## [Unreleased]

### Added

- 메뉴 막대 아이콘과 읽지 않은 알림 개수 표시. 오른쪽 클릭 메뉴에서 정보 보기와 종료
- Atlassian 계정 이메일과 API token으로 로그인. 토큰은 macOS 키체인에 저장
- 알림 목록: 보낸 사람, 메시지, 시간, 제품, 그룹 알림 요약 표시. 여러 페이지 알림을 끝까지 가져옴
- 알림을 누르면 브라우저에서 열고 읽음으로 표시. 행마다 읽음 버튼. 서버 반영에 실패하면 원래대로 되돌리고 경고 표시
- 60초마다 새 알림 확인. 잠자기에서 깨어날 때, 화면 잠금을 풀 때, 네트워크가 돌아올 때 바로 확인
- 새 알림이 오면 macOS 알림 표시. 앱을 켠 직후에는 기존 알림을 새 알림으로 알리지 않음
- 오프라인, 인증 오류, 요청 한도 초과 등 상태별 화면
- 정보 화면: 버전과 Atlassian 비제휴 고지
- 한국어·영어 화면
- `.app` 번들 생성 스크립트(`scripts/bundle.sh`)와 DMG 생성 스크립트(`scripts/make-dmg.sh`). 버전은 git tag에서 가져옴
