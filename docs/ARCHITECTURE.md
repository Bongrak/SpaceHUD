# SpaceHUD 구조 메모 (Architecture notes)

개발을 이어받는 사람을 위한 내부 메모다. 사용법은 [README](../README.md)에 있다.

Notes for contributors, in Korean: where each piece lives and why it is built this way. See the [README](../README.md) for usage.

## 소스 구조와 핵심 구현

- `Sources/SpaceHUD/SpaceMonitor.swift`
  - SIP 해제 없이 `CGSMainConnectionID`, `CGSGetActiveSpace`, `CGSCopyManagedDisplaySpaces`, `CGSCopyWindowsWithOptionsAndTags` 사용
  - 비공개 CGS 함수는 `CGSPrivate`가 실행 중에 `dlsym`으로 찾는다(정적 링크하면 macOS 업데이트로 이름이 바뀔 때 앱이 시작도 못 함). 못 찾으면 그 기능만 꺼지고 기존 대체 길(NSWorkspace 알림, 한 칸짜리 스냅샷, `canJoinAllSpaces` 패널)로 간다
  - 2초 주기 백그라운드 RAM 캐시로 모든 스페이스의 창 목록을 미리 보관 → 전환 시 API 대기 없이 `0.01ms` 예측 표시
  - `CGSRegisterConnectionNotifyProc` (`1400/1401/1402` Space 이벤트, `1204~1207` Mission Control 이벤트) 등록
  - 미션 컨트롤 판정(macOS 27.2 실측): 미션 컨트롤은 Dock이 아니라 `WindowManager`가 그린다. 열려 있는 동안만 화면 전체 크기 WindowManager 창(layer 19, 여는 중엔 18)과 스페이스 막대(layer 14·15)가 화면에 있다. 평소 WindowManager 창은 음수 layer(배경)뿐이다. Dock 바는 화면 전체 크기 layer-20 Dock 창이라 일반 데스크톱과 미션 컨트롤 양쪽에 다 있어서 신호로 쓰지 않는다. 창 주인 이름과 layer는 화면 기록 권한 없이도 읽힌다(창 제목만 숨겨짐). CGS 1204~1207 이벤트는 실측한 맥에서 오지 않았다.
  - `--debug`에서는 0.25초마다 판정이 바뀔 때 `MC-watch result=… rule=… windows=[…]` 한 줄을 남긴다.
  - 모니터가 여럿이면 모든 디스플레이의 스페이스를 캐시하고, 예측은 마우스가 있는 디스플레이, 확정 이벤트는 활성 스페이스가 속한 디스플레이 기준
- `Sources/SpaceHUD/SpacePredictor.swift`
  - 0ms 예측 번호 규칙(순수 로직). 예측이 살아 있으면 그 위에서 한 칸, 없으면 캐시의 확정 스페이스에서 한 칸 간다. 핑 때 `CGSGetActiveSpace`를 새로 읽지 않는다(Karabiner가 키를 몇 ms 먼저 맥에 넘기면 이미 새 값이라 한 칸 더 가 버린다)
  - 키보드: macOS는 넘김 애니메이션 중 들어온 `Ctrl+←/→`를 버린다(아주 빠르게 4번 → 화면 2번). 앞 예측 뒤 0.3초 안의 핑은 번호를 올리지 않는다(`Predicted move held`). 그 뒤의 핑은 맥이 받아 주므로 한 칸 더 간다(천천히 연타 정상). 예전엔 핑마다 쌓아서 화면 2번·HUD 5번이 됐다
  - 트랙패드: 맥이 넘김 중 쓸기를 이어 받는다(--debug 로그: 0.375초 간격 두 번 → 두 칸). 막지 않고 예전처럼 연속 예측한다
  - 확정 이벤트(`1401`·workspace)는 마지막 입력 약 1.05초 뒤 한 번만 온다(--debug 로그 실측). 확정이 오면 HUD를 실제 번호로 맞추고, 확정이 안 오면 마지막 예측 1.3초 뒤 확인에서 떠 있는 HUD만 제자리에서 고친다(닫힌 HUD는 다시 띄우지 않음)
  - 화면 없이 시험: `tools/prediction-test/run.sh`(예측 번호), `tools/monitor-test/run.sh`(모니터 0개, 미션 컨트롤 판정, 도트 16칸, X/Y 범위, 이름 조회 시간·이전, 지금 맥의 칸 배치 읽기(읽기만))
- `Sources/SpaceHUD/SpaceNames.swift` (데스크톱 이름 규칙, 순수 로직)
  - 이름 키: 일반 데스크톱은 `desk:<디스플레이 UUID>:<그 모니터 안 일반 데스크톱 순번(전체화면 칸 빼고)>`, 전체화면·분할 전체화면은 `apps:<번들 ID들 정렬>`(앱 조합). 모니터 A·B의 1번이 이름을 나눠 갖지 않고, 전체화면을 풀었다 다시 만들어도(새 칸이 맨 뒤에 생겨도) 같은 이름이 나온다
  - 전체화면 기본 이름은 미션 컨트롤처럼 `Safari 및 메모`(영어: `Safari and Notes`)(CGS 칸 정보 `TileLayoutManager.TileSpaces`의 appName, 왼쪽부터). 정한 이름이 우선
  - 키와 기본 이름은 2초 백그라운드 캐시가 미리 만들어 `SpaceSnapshot.nameKey/defaultTitle`에 담는다. HUD 0ms 경로의 `SettingsStore.displayName(for:)`은 사전 한 번 찾기만 한다
  - 예전 키(`"1"`, `"2"`)는 앱 시작 때 메인 모니터의 그 번호 칸이 일반 데스크톱이면 그 칸 키로 옮긴다. 전체화면 칸에 걸린 예전 이름은 앱 조합에 붙이지 않고 `unplaced:N`에 보관해 설정 창에 안내한다
  - 설정 창 '데스크톱 이름' 절(모니터별 목록, 열린 앱 힌트)과 메뉴바 `현재 데스크톱 이름 지정…`(입력칸 자동 포커스). 칸 배치가 바뀔 때만 `SpaceMonitor.onLayoutChange`가 알린다
- `Sources/SpaceHUD/InstantTriggers.swift`
  - **키보드 0ms:** `127.0.0.1:49271` 로컬 UDP 리스너 (Karabiner가 `Ctrl+←/→` 때 `spacehud-ping L/R` 호출. 설정법은 README의 Karabiner 절과 `tools/karabiner/spacehud.json`)
  - **트랙패드 0ms:** `MultitouchSupport.framework` (`MTDeviceCreateList`, `MTRegisterContactFrameCallback`)로 3~4손가락 가로/세로 쓸기 권한 없이 즉시 감지
  - 앱이 뜬 뒤 연결된 트랙패드(로그인 뒤 켠 블루투스 매직 트랙패드 등)는 IOKit `AppleMultitouchDevice` 새 장치 알림을 받아 0.8초 뒤 다시 붙인다
- `Sources/SpaceHUD/HUDPanelController.swift`
  - `CGSSpaceCreate` + `CGSSpaceSetAbsoluteLevel(..., 400)` + `CGSShowSpaces` + `CGSAddWindowsToSpaces`로 독립 시스템 오버레이 스페이스에 상시 마운트 → macOS 슬라이드 애니메이션 중에도 보류 없이 즉시 렌더링
  - `refreshOnly: true` 갱신은 이미 닫힌 HUD를 다시 띄우지 않음
- `Sources/SpaceHUD/Localization.swift`, `Resources/{en,ko}.lproj`
  - 화면 문구는 영어 원문을 키로 `L("…")`/`LF("…", …)`로 찾고, 한국어는 `Resources/ko.lproj/Localizable.strings`에 있다. 시스템 언어가 한국어면 한국어, 그 밖에는 영어(`CFBundleDevelopmentRegion` = en)
  - HUD 0ms 경로의 문구(`데스크톱 N`, `열린 창 N개`, `+N개`, ` 및 `)는 `HotStrings`가 처음 한 번만 찾아 두고 그 뒤로는 `String(format:)`만 한다
  - 앱 번들 없이 도는 도구·시험은 `SPACEHUD_LPROJ=Resources/ko.lproj`처럼 언어 폴더를 고른다. 문구 표 검사: `tools/l10n-check/run.sh`
- `Sources/SpaceHUD/HUDView.swift` & `SettingsStore.swift` & `SettingsWindowController.swift`
  - 테마 12종: 기존 5종 (`Midnight Glass`, `Frosted Light`, `Obsidian Neon`, `Warm Amber`, `Pure Minimal`) + 새 7종 (`Bong Lab`, `Night Pastel`, `Lavender Milk`, `Mint Soda`, `Peach Cream`, `Editorial Paper`, `Terminal`)
  - 테마 값은 `SettingsStore.swift`의 `HUDThemeSpec` 한 곳에 모여 있다(색, 모서리, 번호 글꼴, 그림자 세기).
  - 테마 미리보기: `tools/theme-preview/render.sh`가 화면에 띄우지 않고 `build/captures/`에 PNG와 글자 대비 측정표를 만든다
  - README 그림: `tools/docs-images/make.sh`가 화면에 띄우지 않고 `docs/images/`(테마 모음, 여러 줄 칩, 설정 창 영어·한국어, 전환 GIF)를 만든다
  - 이름 줄에 `.monospaced`를 쓰지 않는다. SF Mono에 한글이 없어 글자 사이가 벌어진다(번호 칸에만 쓴다)
  - 창 이름 칩: 기본은 `여러 줄 고정`(최대 2~4줄, 기본 3줄, 넘치면 마지막에 `+N개` 칩). 설정에서 `한 줄 흐르기`(예전 방식)로 바꿀 수 있다. 줄 나누기는 `HUDChipMetrics.pack`(칩 순서 그대로). HUD 패널은 4줄까지 들어가게 높게 잡고 카드를 위치 기준 끝(상단=윗변, 하단=아랫변, 화면 중앙=가운데)에 붙여 줄 수가 바뀌어도 위치·X/Y 미세 조정이 그대로다
  - 배경 전용 투명도(`30~100%`), 위치 프리셋 + X/Y 1px 미세 조정, `0.1초` 단위 표시 시간(`0.5~5.0초`), 설정 창 하단 실시간 미리보기
- `Sources/SpaceHUD/AppDelegate.swift`
  - Mission Control 진입/종료 차단 및 마우스 클릭/앱 활성화/ESC 복구, 연속 스와이프 `hudGeneration` 가드, 메뉴바 `로그인 시 자동 실행` (`SMAppService.mainApp`, 시스템 설정 → 로그인 항목에 보임. 예전 `~/Library/LaunchAgents/com.bong.spacehud.plist`가 이 앱을 가리키면 첫 실행 때 새 방식으로 등록하고, 등록이 켜진 것을 확인한 뒤에만 옛 plist를 지운다), 중복 실행 막기(같은 번들 ID가 이미 돌면 새로 뜬 쪽이 바로 끝남)
- 앱 아이콘: `Resources/AppIcon.icns`(커밋됨)를 `build.sh`가 앱 Resources에 넣고 Info.plist `CFBundleIconFile`에 적는다
  - 원본은 그리는 스크립트 `tools/app-icon/AppIcon.swift`(HUD 카드 한 장: 번호 칸·도트·오른쪽으로 밀려 나가는 창 이름 칩 줄). 32px 이하는 번호 칸을 키우고 칩을 한 줄로 줄인 그림을 따로 그린다
  - 시안 3가지(`midnight` 기본, `pastel`, `bonglab`) 비교: `tools/app-icon/variants.png`. 바꾸기: `tools/app-icon/make.sh pastel` 후 `./build.sh`
- `Sources/ping/spacehud-ping.c`
  - Karabiner에서 호출하는 초경량 UDP 핑 바이너리 (`build.sh`가 `.app/Contents/MacOS/spacehud-ping`으로 빌드)

## 빌드 주의사항 (macOS 27 Command Line Tools)

- Command Line Tools만 깔린 `swiftc` 환경에서는 `SwiftUIMacros.StateMacro` 플러그인이 없어 `@State` 사용 시 컴파일 에러가 발생합니다.
- 모든 뷰 상태는 `ObservableObject` + `@ObservedObject`로 유지하면 경고/에러 없이 클린 빌드됩니다.
- 서명: `build.sh`는 로그인 키체인에 `SpaceHUD Local Signing` 코드 서명 인증서(자체 서명)가 있으면 그것으로 앱과 `spacehud-ping`을 서명하고, 없으면 ad-hoc으로 서명합니다. 고정 인증서로 서명하면 designated requirement가 빌드마다 같아서 새 판을 설치해도 화면 기록 권한이 풀리지 않습니다(ad-hoc은 빌드마다 바뀌어 권한이 풀림). 다른 이름의 인증서는 `SPACEHUD_SIGN_IDENTITY="이름" ./build.sh`로 씁니다.
