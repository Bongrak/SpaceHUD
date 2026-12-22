# SpaceHUD

[English](#english) · [한국어](#한국어)

<a id="english"></a>

A tiny native macOS menu bar app that shows the desktop (Space) number, position dots and the open windows the moment you switch desktops, with no lag.

![SpaceHUD intro: the HUD stays centered while the desktops behind it change, then cycles through the 12 themes](docs/images/intro.gif)

Animated intro, with a real recording near the end. [High-quality video (MP4, 1080p, 60 fps)](https://github.com/Bongrak/SpaceHUD/releases/download/v1.0.0/SpaceHUD-intro.mp4)

![SpaceHUD on a real MacBook Air: the HUD appears the moment you switch, across full-screen and Split View desktops](docs/images/demo.gif)

Real recording on a MacBook Air, desktops 2 → 3 → 4 → 5 → 4 → 3 → 2, zoomed in on the HUD. [High-quality video (MP4, full resolution, 60 fps)](https://github.com/Bongrak/SpaceHUD/releases/download/v1.0.0/SpaceHUD-demo.mp4)

## Features

- **0 ms HUD on switch**: three/four-finger trackpad swipes are caught as they start, and the HUD shows the new desktop on the first frame of the slide animation, not after it.
- **Keyboard too**: with an optional Karabiner-Elements rule, `Ctrl+←/→` shows the HUD instantly as well (see below).
- **What's open there**: app names and window titles as chips. Fixed rows (2–4 rows, the rest fold into a `+N more` chip) or a single scrolling line.
- **Desktop names**: name every desktop per display in Settings, or the current one from the menu bar. Full-screen and Split View spaces keep their name by the apps in them, so it comes back when you make the same full screen again.
- **Multiple displays**: follows the display under the mouse; each display has its own numbers and names.
- **12 themes**, background opacity, position (top / center / bottom) with 1 px X/Y nudging, display time in 0.1 s steps, and a live preview.
- **Menu bar badge** with the current desktop number, launch at login, English and Korean UI (follows the system language).

The HUD up close (1 → 2 → 3):

![Switching desktop 1 → 2 → 3](docs/images/switch.gif)

![All 12 themes](docs/images/themes.png)

Fixed rows with 4, 9 and 15 windows:

![Window name chips on fixed rows](docs/images/rows.png)

Settings:

![Settings window](docs/images/settings-en.png)

## Requirements

- macOS 14 Sonoma or later
- Apple silicon or Intel Mac (the release DMG runs on both; `build.sh` builds for the Mac it runs on)
- Only to build from source: Xcode or the Command Line Tools (`xcode-select --install`)

## Install

### Download

1. Download `SpaceHUD-x.y.z.dmg` from [Releases](https://github.com/Bongrak/SpaceHUD/releases/latest).
2. Open it and drag **SpaceHUD** onto **Applications**.
3. Open SpaceHUD from Applications. The first time, macOS may say it cannot verify the developer:
   - macOS 15 Sequoia or later: click **Done**, then System Settings → Privacy & Security → scroll down → **Open Anyway** next to SpaceHUD.
   - macOS 14 Sonoma: right-click SpaceHUD.app → **Open** → **Open** works too (so does the Settings button above).
   - Or in Terminal: `xattr -dr com.apple.quarantine /Applications/SpaceHUD.app`

SpaceHUD is not notarized by Apple: it is a personal open-source project without a paid Apple Developer account. You can read and build every line yourself (below). Releases are signed with the same self-signed certificate every time, so Screen Recording permission stays on when you update to a newer release.

### Build from source

```bash
git clone https://github.com/Bongrak/SpaceHUD.git
cd SpaceHUD
./build.sh
rm -rf /Applications/SpaceHUD.app
cp -R build/SpaceHUD.app /Applications/SpaceHUD.app
open /Applications/SpaceHUD.app
```

### After installing

A number badge appears in the menu bar. Switch desktops to see the HUD.

**Window titles need Screen Recording permission.** macOS hides other apps' window titles unless an app has Screen Recording permission. SpaceHUD never captures your screen; it only reads window titles. Without it the HUD still shows the desktop number and app names. To allow it: menu bar badge → **Allow Window Title Access…** → turn SpaceHUD on in System Settings → Privacy & Security → Screen Recording.

**Optional, when you build yourself: a self-signed certificate keeps that permission across rebuilds.** Without one, `build.sh` signs ad-hoc, and macOS treats every new build as a new app, so you turn Screen Recording on again after each rebuild. To avoid that, make a code-signing certificate once:

1. Open Keychain Access → menu **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name: `SpaceHUD Local Signing`, Identity Type: Self-Signed Root, Certificate Type: **Code Signing** → Create.
3. Run `./build.sh` again. It prints `identity: SpaceHUD Local Signing`.

A certificate with another name works too: `SPACEHUD_SIGN_IDENTITY="My Cert" ./build.sh`. `./build.sh --release` builds a universal app (Apple silicon + Intel).

Debug log: run `/Applications/SpaceHUD.app/Contents/MacOS/SpaceHUD --debug` and read `~/Library/Logs/SpaceHUD.log`.

## Tip: 0 ms for the keyboard too (Karabiner-Elements)

Trackpad swipes are 0 ms out of the box. For `Ctrl+←/→`, macOS only says the desktop changed after the slide ends, so the HUD comes a little late. [Karabiner-Elements](https://karabiner-elements.pqrs.org/) can tell SpaceHUD the moment you press the key:

1. Install and open Karabiner-Elements.
2. Copy the rule from this repository:
   ```bash
   mkdir -p ~/.config/karabiner/assets/complex_modifications
   cp tools/karabiner/spacehud.json ~/.config/karabiner/assets/complex_modifications/
   ```
3. Karabiner-Elements Settings → **Complex Modifications** → **Add predefined rule** → **Enable** next to `SpaceHUD: Ctrl+←/→ desktop switch sends a 0 ms signal to the HUD`.
4. Press `Ctrl+→`: the HUD now appears together with the slide.

The rule takes `Ctrl+←/→` from either Control key, sends it on as left `Control+←/→` (so macOS still switches the desktop), and also runs `spacehud-ping L/R` (a tiny helper inside the app that sends one UDP packet to `127.0.0.1:49271`).

The rule calls the helper at `/Applications/SpaceHUD.app/Contents/MacOS/spacehud-ping`. If SpaceHUD is somewhere else, change both `shell_command` paths in the copied `spacehud.json` before adding the rule. Otherwise the key still switches desktops but the 0 ms signal silently never arrives, and the HUD comes late as before.

To leave out a device such as a mouse with programmable buttons, add `"conditions": [{"type": "device_unless", "identifiers": [{"vendor_id": …, "product_id": …}]}]` to the rule.

## Private macOS APIs

SpaceHUD uses private macOS APIs (CoreGraphics Services for Spaces and an overlay space, and `MultitouchSupport.framework` for raw trackpad touches). That is how it knows the desktop layout and catches swipes before the animation, without SIP changes or Accessibility permission. It also means:

- it cannot be distributed through the Mac App Store, and
- a future macOS update may break parts of it. Private functions are looked up at run time, so a missing one turns only that feature off (falling back to public notifications) instead of crashing the app.

## Privacy

SpaceHUD sends nothing over the network. Its only socket is a UDP listener on `127.0.0.1:49271` (this Mac only) for the optional keyboard signal. Window titles are read to draw the HUD and are never saved or sent anywhere (only when you start it with `--debug` does it write a local log, which can include app names). Settings and desktop names are stored in the app's own preferences.

## Development

- Tests without touching the screen: `tools/prediction-test/run.sh`, `tools/monitor-test/run.sh`, `tools/l10n-check/run.sh`
- Off-screen renders: `tools/theme-preview/render.sh` (into `build/captures/`), `tools/docs-images/make.sh` (`themes.png`, `rows.png`, `switch.gif`, `settings-en.png`, `settings-ko.png` in `docs/images/`; the demo GIF at the top is a real screen recording and is not made by this script)
- How it works inside: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## License

[MIT](LICENSE)

---

<a id="한국어"></a>

# SpaceHUD (한국어)

맥에서 데스크톱(Space)을 바꾸는 순간, 지연 없이 데스크톱 번호·위치 도트·열린 창 이름을 띄워 주는 작은 메뉴바 앱입니다.

![SpaceHUD 소개 영상: HUD는 가운데 그대로 있고 뒤의 데스크톱만 바뀐 다음, 테마 12종이 차례로 나온다](docs/images/intro.gif)

움직임을 그려서 만든 소개 영상이고, 뒤쪽에 실제 녹화가 나옵니다. [고화질 영상(MP4, 1080p, 60fps)](https://github.com/Bongrak/SpaceHUD/releases/download/v1.0.0/SpaceHUD-intro.mp4)

![실제 맥북에어에서 전체화면·분할 데스크톱을 넘기는 순간 HUD가 뜨는 모습](docs/images/demo.gif)

맥북에어에서 실제로 녹화했습니다. 데스크톱 2 → 3 → 4 → 5 → 4 → 3 → 2, HUD 부분 확대. [고화질 영상(MP4, 원본 해상도, 60fps)](https://github.com/Bongrak/SpaceHUD/releases/download/v1.0.0/SpaceHUD-demo.mp4)

## 기능

- **전환 순간 0ms 표시**: 트랙패드 3~4손가락 쓸기를 시작하는 순간 잡아서, 넘김 애니메이션이 끝난 뒤가 아니라 첫 장면부터 새 데스크톱 번호를 보여 줍니다.
- **키보드도 0ms**: Karabiner-Elements 규칙을 더하면 `Ctrl+←/→`도 바로 뜹니다(아래 참고).
- **그 데스크톱에 열린 것**: 앱 이름과 창 제목을 칩으로 보여 줍니다. 여러 줄 고정(2~4줄, 넘치면 `+N개` 칩) 또는 한 줄 흐르기.
- **데스크톱 이름**: 설정 창에서 모니터별로 모든 데스크톱 이름을 한 번에 정하거나, 메뉴바에서 지금 데스크톱만 정합니다. 전체화면·분할 전체화면은 안에 든 앱 조합에 이름이 붙어서, 같은 앱으로 전체화면을 다시 만들어도 이름이 돌아옵니다.
- **모니터 여러 대**: 마우스가 있는 모니터를 따라가고, 모니터마다 번호와 이름이 따로입니다.
- **테마 12종**, 배경 투명도, 위치(상단·중앙·하단)와 X/Y 1px 미세 조정, 0.1초 단위 표시 시간, 실시간 미리보기.
- **메뉴바 번호 배지**, 로그인 시 자동 실행, 영어·한국어 화면(시스템 언어를 따름).

HUD 확대 (1 → 2 → 3):

![데스크톱 1 → 2 → 3 전환](docs/images/switch.gif)

![테마 12종](docs/images/themes.png)

창 4·9·15개일 때 여러 줄 고정:

![여러 줄 고정 창 이름 칩](docs/images/rows.png)

설정 창:

![설정 창](docs/images/settings-ko.png)

## 요구 사항

- macOS 14 Sonoma 이상
- 애플 실리콘 또는 인텔 맥(릴리스 DMG는 둘 다에서 돌고, `build.sh`는 실행한 맥의 CPU용으로 빌드)
- 직접 빌드할 때만: Xcode 또는 Command Line Tools(`xcode-select --install`)

## 설치

### 내려받기

1. [Releases](https://github.com/Bongrak/SpaceHUD/releases/latest)에서 `SpaceHUD-x.y.z.dmg`를 받습니다.
2. 열어서 **SpaceHUD**를 **Applications**(응용 프로그램)로 끌어 넣습니다.
3. 응용 프로그램에서 SpaceHUD를 엽니다. 처음에 "확인되지 않은 개발자" 경고가 나올 수 있습니다:
   - macOS 15 Sequoia 이상: **완료**를 누른 뒤 시스템 설정 → 개인정보 보호 및 보안 → 아래로 내려 SpaceHUD 옆 **그래도 열기**.
   - macOS 14 Sonoma: SpaceHUD.app을 오른쪽 클릭 → **열기** → **열기**도 됩니다(위 설정 버튼도 됨).
   - 또는 터미널: `xattr -dr com.apple.quarantine /Applications/SpaceHUD.app`

SpaceHUD는 애플 공증을 받지 않았습니다. 유료 Apple 개발자 계정 없이 하는 개인 오픈소스 프로젝트라서입니다. 모든 코드를 읽고 직접 빌드할 수 있습니다(아래). 릴리스는 매번 같은 자체 서명 인증서로 서명해서, 새 릴리스로 업데이트해도 화면 기록 권한이 유지됩니다.

### 소스에서 빌드

```bash
git clone https://github.com/Bongrak/SpaceHUD.git
cd SpaceHUD
./build.sh
rm -rf /Applications/SpaceHUD.app
cp -R build/SpaceHUD.app /Applications/SpaceHUD.app
open /Applications/SpaceHUD.app
```

### 설치한 뒤

메뉴바에 번호 배지가 생깁니다. 데스크톱을 바꾸면 HUD가 뜹니다.

**창 제목을 보려면 화면 기록 권한이 필요합니다.** macOS는 화면 기록 권한이 없는 앱에게 다른 앱의 창 제목을 숨깁니다. SpaceHUD는 화면을 찍지 않고 창 제목만 읽습니다. 권한이 없어도 데스크톱 번호와 앱 이름은 나옵니다. 켜는 법: 메뉴바 배지 → **창 제목 읽기 권한 허용하기…** → 시스템 설정 → 개인정보 보호 및 보안 → 화면 기록에서 SpaceHUD를 켭니다.

**선택(직접 빌드할 때): 자체 서명 인증서가 있으면 다시 빌드해도 권한이 유지됩니다.** 인증서가 없으면 `build.sh`가 ad-hoc으로 서명하고, macOS는 새 빌드를 새 앱으로 봐서 빌드할 때마다 화면 기록 권한을 다시 켜야 합니다. 한 번만 인증서를 만들어 두면 됩니다:

1. 키체인 접근 → 메뉴 **키체인 접근 → 인증서 지원 → 인증서 생성…**
2. 이름: `SpaceHUD Local Signing`, 신원 유형: 자체 서명 루트, 인증서 유형: **코드 서명** → 생성.
3. `./build.sh`를 다시 실행하면 `identity: SpaceHUD Local Signing`이 찍힙니다.

다른 이름의 인증서는 `SPACEHUD_SIGN_IDENTITY="내 인증서" ./build.sh`로 씁니다. `./build.sh --release`는 애플 실리콘·인텔 겸용(universal) 앱을 만듭니다.

디버그 로그: `/Applications/SpaceHUD.app/Contents/MacOS/SpaceHUD --debug`로 실행하면 `~/Library/Logs/SpaceHUD.log`에 남습니다.

## 팁: 키보드도 0ms로 (Karabiner-Elements)

트랙패드 쓸기는 설치만 하면 0ms입니다. 키보드 `Ctrl+←/→`는 macOS가 넘김이 끝난 뒤에야 알려 줘서 HUD가 조금 늦게 뜹니다. [Karabiner-Elements](https://karabiner-elements.pqrs.org/)가 키를 누르는 순간 SpaceHUD에 알려 주게 하면 됩니다:

1. Karabiner-Elements를 설치하고 켭니다.
2. 이 저장소의 규칙을 복사합니다.
   ```bash
   mkdir -p ~/.config/karabiner/assets/complex_modifications
   cp tools/karabiner/spacehud.json ~/.config/karabiner/assets/complex_modifications/
   ```
3. Karabiner-Elements 설정 → **Complex Modifications** → **Add predefined rule** → `SpaceHUD: Ctrl+←/→ desktop switch sends a 0 ms signal to the HUD` 옆 **Enable**.
4. `Ctrl+→`를 누르면 HUD가 넘김과 함께 뜹니다.

규칙은 왼쪽·오른쪽 어느 Control로 누른 `Ctrl+←/→`든 받아 왼쪽 `Control+←/→`로 보내고(그래서 macOS 데스크톱 전환은 그대로 됩니다), `spacehud-ping L/R`(앱 안의 작은 도우미, `127.0.0.1:49271`로 UDP 한 번)을 더 부릅니다.

규칙은 도우미를 `/Applications/SpaceHUD.app/Contents/MacOS/spacehud-ping` 경로로 부릅니다. SpaceHUD를 다른 곳에 두었다면 규칙을 추가하기 전에 복사한 `spacehud.json`의 `shell_command` 경로 두 곳을 고칩니다. 고치지 않으면 키로 데스크톱은 넘어가지만 0ms 신호는 아무 오류 없이 가지 않고, HUD는 예전처럼 늦게 뜹니다.

버튼을 바꿔 쓰는 마우스처럼 특정 기기를 빼려면 규칙에 `"conditions": [{"type": "device_unless", "identifiers": [{"vendor_id": …, "product_id": …}]}]`를 더합니다.

## 비공개 macOS API

SpaceHUD는 비공개 macOS API(Space 정보와 오버레이 공간을 위한 CoreGraphics Services, 트랙패드 터치를 읽는 `MultitouchSupport.framework`)를 씁니다. 그래서 SIP를 끄거나 손쉬운 사용 권한 없이도 데스크톱 배치를 알고, 애니메이션보다 먼저 쓸기를 잡습니다. 대신:

- 맥 앱스토어로 배포할 수 없고,
- 앞으로 macOS가 바뀌면 일부 기능이 깨질 수 있습니다. 비공개 함수는 실행 중에 찾기 때문에, 없어진 함수가 있으면 앱이 죽지 않고 그 기능만 꺼져 공개 알림 방식으로 돌아갑니다.

## 개인정보

SpaceHUD는 네트워크로 아무것도 보내지 않습니다. 쓰는 소켓은 키보드 신호(선택)를 받는 `127.0.0.1:49271` UDP 하나뿐이고 이 맥 안에서만 열립니다. 창 제목은 HUD를 그리는 데만 읽고 저장하거나 보내지 않습니다(`--debug`로 켰을 때만 이 맥에 로그를 남기고, 거기에 앱 이름이 들어갈 수 있습니다). 설정과 데스크톱 이름은 앱 자체 환경설정에 저장됩니다.

## 개발

- 화면을 건드리지 않는 시험: `tools/prediction-test/run.sh`, `tools/monitor-test/run.sh`, `tools/l10n-check/run.sh`
- 화면 밖 렌더: `tools/theme-preview/render.sh`(`build/captures/`), `tools/docs-images/make.sh`(`docs/images/`의 `themes.png`, `rows.png`, `switch.gif`, `settings-en.png`, `settings-ko.png`. 맨 위 데모 GIF는 실제 화면 녹화라 이 스크립트로 만들지 않습니다)
- 내부 구조: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## 라이선스

[MIT](LICENSE)
