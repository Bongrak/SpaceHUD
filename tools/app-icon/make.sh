#!/bin/bash
# 앱 아이콘을 다시 만든다(화면에 띄우지 않음).
#   tools/app-icon/make.sh            추천안(midnight)으로 Resources/AppIcon.icns + 시안 비교 이미지
#   tools/app-icon/make.sh pastel     다른 시안으로 바꾸기(midnight | pastel | bonglab)
# 결과: Resources/AppIcon.icns(커밋), tools/app-icon/variants.png(시안 3가지 비교), build/app-icon/
set -euo pipefail
# 이 맥의 CPU(arm64 = 애플 실리콘, x86_64 = 인텔)로 빌드한다.
ARCH="$(uname -m)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VARIANT="${1:-midnight}"
B="$ROOT/build/app-icon"
mkdir -p "$B" "$ROOT/Resources"
swiftc -O -target "$ARCH-apple-macosx14.0" -framework AppKit "$ROOT/tools/app-icon/AppIcon.swift" -o "$B/AppIcon"
rm -rf "$B/AppIcon.iconset"
"$B/AppIcon" iconset "$VARIANT" "$B/AppIcon.iconset"
iconutil -c icns "$B/AppIcon.iconset" -o "$ROOT/Resources/AppIcon.icns"
"$B/AppIcon" sheet "$ROOT/tools/app-icon/variants.png"
echo "wrote Resources/AppIcon.icns ($VARIANT), tools/app-icon/variants.png"
