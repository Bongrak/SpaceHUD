#!/bin/bash
# 테마 미리보기 PNG를 화면에 띄우지 않고 그린다. 결과: build/captures/
#  - 테마마다 밝은/어두운 바탕화면 위 카드(배경 투명도 94%, 50%)
#  - 비교 한 장(00 비교 전체 94.png, 00 비교 전체 50.png)
#  - 설정 창 테마 고르기(00 설정 창 테마 고르기.png, 화면 밖 창에서 그림)
#  - 창 이름 여러 줄 고정: 테마 12종 × 창 1·4·9·15개(10 여러 줄 비교 최대N줄.png), Bong Lab 9개 전후(한 줄 흐르기 대조)
#  - 데스크톱 이름: 설정 창 전체(20 설정 창 데스크톱 이름.png), HUD 제목 예시(21 HUD 제목 예시.png)
#  - 글자 대비 측정(대비 측정.txt, Pillow 필요)
set -euo pipefail
# 이 맥의 CPU(arm64 = 애플 실리콘, x86_64 = 인텔)로 빌드한다.
ARCH="$(uname -m)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# 문구 언어: 기본 한국어. 영어로 보려면 SPACEHUD_LPROJ="$ROOT/Resources/en.lproj" tools/theme-preview/render.sh
export SPACEHUD_LPROJ="${SPACEHUD_LPROJ:-$ROOT/Resources/ko.lproj}"
S="$ROOT/Sources/SpaceHUD"; T="$ROOT/tools/theme-preview"; B="$ROOT/build/theme-preview"; OUT="$ROOT/build/captures"
mkdir -p "$B" "$OUT"
FLAGS=(-O -target "$ARCH-apple-macosx14.0" -framework AppKit -framework SwiftUI)
swiftc "${FLAGS[@]}" "$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$T/stub.swift" "$T/card/main.swift" -o "$B/card"
swiftc "${FLAGS[@]}" "$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$S/SettingsWindowController.swift" "$T/stub.swift" "$T/settings/main.swift" -o "$B/settings"
"$B/card" "$OUT" 0.94
"$B/card" "$OUT" 0.5
swiftc "${FLAGS[@]}" "$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$T/stub.swift" "$T/rows/main.swift" -o "$B/rows"
"$B/settings" "$OUT/00 설정 창 테마 고르기.png"
"$B/settings" "$OUT/12 설정 창 창 많음 미리보기 3줄.png" 6 3
"$B/settings" "$OUT/13 설정 창 창 많음 미리보기 4줄.png" 6 4
"$B/settings" "$OUT/20 설정 창 데스크톱 이름.png" 2 3 1220
swiftc "${FLAGS[@]}" "$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$T/stub.swift" "$T/names/main.swift" -o "$B/names"
"$B/names" "$OUT/21 HUD 제목 예시.png"
for n in 2 3 4; do "$B/rows" "$OUT" "$n"; done
python3 "$T/contrast.py" "$OUT" > "$OUT/대비 측정.txt" && echo "wrote 대비 측정.txt"
