[English](INSTALL.en.md) | 한국어

# 설치 안내

Atlarm은 아직 초기 개발 단계다. 기능과 설치 방법이 바뀔 수 있다.

## 준비물

- macOS 14(Sonoma) 이상
- Apple Silicon Mac. 배포하는 DMG는 arm64용으로만 빌드한다. Intel Mac에서는
  [소스에서 빌드](../README.md#소스에서-빌드)해야 한다
- Atlassian Cloud 계정과 API token(아래 [API token 만들기](#api-token-만들기) 참고)
- Atlassian 사이트 주소. 브라우저에서 Jira나 Confluence를 열었을 때 주소창의 `your-site.atlassian.net` 부분이다

## DMG로 설치

1. [GitHub Releases](https://github.com/ones1kk/atlarm/releases)에서 `Atlarm-<버전>.dmg`를 받는다.
   아직 릴리스가 없으면 [소스에서 빌드](../README.md#소스에서-빌드)한다
2. DMG를 열고 `Atlarm.app`을 `Applications` 폴더로 끌어다 놓는다
3. DMG를 꺼낸다(Finder 사이드바에서 꺼내기)
4. 응용 프로그램 폴더에서 Atlarm을 연다. 처음 열 때는 아래 Gatekeeper 경고가 뜬다

Atlarm은 메뉴 막대 앱이라 Dock에 아이콘이 생기지 않는다. 실행하면 메뉴 막대에 종 모양 아이콘이 나타난다.
로그인한 계정이 없으면 로그인 창도 함께 열린다. 메뉴 막대에 아이콘이 보이지 않으면(메뉴 막대가 꽉 찼거나 노치에 가려진 경우)
응용 프로그램 폴더나 Launchpad에서 Atlarm을 다시 열면 같은 내용의 창이 열린다. 창을 닫아도 Atlarm은 메뉴 막대에서 계속 실행된다.

### "확인되지 않은 개발자" 경고가 뜰 때

Atlarm은 아직 Apple 공증(notarization)을 받지 않았다. 그래서 인터넷에서 받은 앱을 처음 열면
macOS가 개발자를 확인할 수 없다거나 악성 코드가 없는지 확인할 수 없다는 경고를 띄우고 실행을 막는다.
이때는 다음 순서로 연다.

1. 경고 창에서 **완료**(또는 **취소**)를 눌러 닫는다. **휴지통으로 이동**은 누르지 않는다
2. **시스템 설정 > 개인정보 보호 및 보안**을 연다
3. 아래쪽 **보안** 항목에 "Atlarm이(가) 차단되었습니다" 같은 문구가 보이면 옆의 **확인 없이 열기**(Open Anyway)를 누른다
4. 다시 뜨는 확인 창에서 **열기**를 누르고, 묻는 경우 Mac 로그인 암호나 Touch ID로 확인한다

이 과정은 한 번만 하면 된다. 메뉴 이름과 순서는 macOS 버전에 따라 조금씩 다를 수 있다.
차단 문구는 앱을 열어 보려고 한 직후에만 잠시 보이므로, 보이지 않으면 앱을 한 번 더 연 뒤 다시 확인한다.

## API token 만들기

Atlarm은 Atlassian 사이트 주소, 계정 이메일, API token으로 로그인한다.

1. <https://id.atlassian.com/manage-profile/security/api-tokens>에 로그인한다
2. **Create API token**을 누른다. **Create API token with scopes**(scope 있는 토큰)는 고르지 않는다
3. 알아보기 쉬운 이름(예: `Atlarm`)과 만료일을 정한다. 만료일은 1~365일 중에서 고를 수 있다
4. 만들어진 토큰을 복사한다. 창을 닫으면 토큰을 다시 볼 수 없다

scope 있는 토큰으로 알림 API가 동작하는지는 아직 확인하지 않았다. 지금은 scope 없는 토큰을 쓴다.

토큰이 만료되면 Atlarm에 "인증 정보가 올바르지 않음" 화면이 뜬다. 새 토큰을 만든 뒤 그 화면에서
**로그아웃**을 누르고 새 토큰으로 다시 로그인한다. 만료일을 달력에 적어 두면 편하다.

## 처음 로그인

1. 처음 실행하면 열리는 로그인 창을 쓴다. 창을 닫았다면 메뉴 막대의 종 아이콘을 누른다
2. **Atlassian 사이트**에 사이트 주소(예: `your-site.atlassian.net`)를 넣는다. `https://`로 시작하는 주소를 통째로 붙여
   넣어도 주소 부분만 쓴다
3. Atlassian 계정 이메일과 위에서 복사한 API token을 넣고 **로그인**을 누른다
4. 로그인이 끝나면 읽지 않은 알림 목록이 나온다

Atlarm은 알림을 항상 이 사이트로 지정해서 가져온다. 사이트를 지정하지 않으면 알림을 하나도 돌려주지 않는 Atlassian
사이트가 있기 때문이다. "이 주소로 Atlassian 사이트를 찾지 못했습니다"가 뜨면 주소에 오타가 없는지 확인한다.

이전 버전에서 로그인한 계정은 사이트 정보가 없어서 "사이트 주소가 필요함" 화면이 뜬다. **로그아웃**을 누르고
사이트 주소를 넣어 다시 로그인한다.

지금은 계정 하나만 쓸 수 있다. 토큰은 macOS 키체인에 저장하고, 계정 정보(이메일, 이름 등)는 앱 설정에 저장한다.

앱을 업데이트하거나 다시 빌드한 뒤 처음 실행하면 macOS가 Atlarm의 키체인 항목 접근을 허용할지 물을 수 있다.
암호를 넣고 **항상 허용**을 누르면 다음부터는 묻지 않는다.

## 알림 권한

첫 로그인에 성공하면 macOS가 Atlarm의 알림을 허용할지 묻는다. **허용**을 누르면 새 알림이 올 때 배너가 뜬다.
앱을 켠 직후에는 이미 있던 알림을 새 알림으로 띄우지 않는다.

허용하지 않았거나 나중에 바꾸려면 **시스템 설정 > 알림 > Atlarm**에서 **알림 허용**을 켠다.

## 로그인할 때 자동으로 실행하기

앱 안에는 아직 이 설정이 없다. 필요하면 **시스템 설정 > 일반 > 로그인 항목**(macOS 버전에 따라
"로그인 항목 및 확장 프로그램")의 **로그인 시 열기** 목록에 Atlarm을 직접 추가한다.

## 업데이트

1. 메뉴 막대의 종 아이콘을 오른쪽 클릭하고 **Atlarm 종료**를 누른다
2. 새 버전 DMG를 받아 `Atlarm.app`을 `Applications` 폴더로 끌어다 놓는다. Finder가 물으면 **대치**를 눌러 기존 앱을 바꾼다
3. Atlarm을 다시 연다

로그인 정보는 그대로 남는다. 새 버전을 처음 열 때 Gatekeeper 경고나 키체인 접근 확인이 다시 뜰 수 있다.

## 삭제

1. 메뉴 막대의 종 아이콘을 오른쪽 클릭하고 **Atlarm 종료**를 누른다
2. 응용 프로그램 폴더에서 `Atlarm.app`을 휴지통으로 옮긴다
3. 앱 설정(계정 정보)을 지운다

   ```sh
   defaults delete io.github.ones1kk.atlarm
   ```

4. 키체인에 저장한 API token을 지운다. 둘 중 하나를 쓴다
   - **키체인 접근** 앱에서 `io.github.ones1kk.atlarm`을 검색해 나오는 항목
     (이름 `io.github.ones1kk.atlarm API token`)을 삭제한다
   - 터미널에서 아래 명령을 실행한다. 한 번에 항목 하나를 지우므로 "could not be found"가 나올 때까지 반복한다

     ```sh
     security delete-generic-password -s io.github.ones1kk.atlarm
     ```

5. 필요하면 <https://id.atlassian.com/manage-profile/security/api-tokens>에서 Atlarm에 쓰던 토큰도 폐기한다
