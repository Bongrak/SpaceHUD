#!/bin/bash
# 화면 없이 0ms 예측 로직(SpacePredictor)과 데스크톱 이름 규칙(SpaceNames)을 시험한다. 결과물은 build/ 안에만 만든다.
set -euo pipefail
# 이 맥의 CPU(arm64 = 애플 실리콘, x86_64 = 인텔)로 빌드한다.
ARCH="$(uname -m)"
ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT_DIR/build/prediction-test"
mkdir -p "$ROOT_DIR/build"
swiftc -target "$ARCH-apple-macosx14.0" \
  "$ROOT_DIR/Sources/SpaceHUD/Localization.swift" \
  "$ROOT_DIR/Sources/SpaceHUD/SpacePredictor.swift" \
  "$ROOT_DIR/Sources/SpaceHUD/SpaceNames.swift" \
  "$ROOT_DIR/tools/prediction-test/main.swift" \
  -o "$OUT"
# 기대값은 한국어 문구(데스크톱 2, A 및 B)로 적었다.
SPACEHUD_LPROJ="$ROOT_DIR/Resources/ko.lproj" "$OUT"
