#!/bin/bash
# 화면 없이 SpaceMonitor·HUD 계산 로직(화면 없음 처리, 미션 컨트롤 판정, 도트 범위, 설정값 경계)을 시험한다.
# 결과물은 build/ 안에만 만든다. 화면·스페이스를 바꾸지 않는다(칸 배치는 읽기만).
set -euo pipefail
# 이 맥의 CPU(arm64 = 애플 실리콘, x86_64 = 인텔)로 빌드한다.
ARCH="$(uname -m)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
S="$ROOT/Sources/SpaceHUD"; OUT="$ROOT/build/monitor-test"
mkdir -p "$ROOT/build"
swiftc -target "$ARCH-apple-macosx14.0" -framework AppKit -framework SwiftUI \
  "$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$S/HUDPanelController.swift" \
  "$ROOT/tools/theme-preview/stub.swift" "$ROOT/tools/monitor-test/main.swift" -o "$OUT"
# 기대값은 한국어 문구(데스크탑 1, A 및 B)로 적었다.
SPACEHUD_LPROJ="$ROOT/Resources/ko.lproj" "$OUT"
