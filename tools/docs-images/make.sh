#!/bin/bash
# README images (docs/images/), drawn off screen: nothing is shown, no desktop is switched.
#   themes.png, rows.png, switch.gif   → tools/docs-images/main.swift (English)
#   settings-en.png, settings-ko.png   → tools/theme-preview/settings (the real settings view)
set -euo pipefail
ARCH="$(uname -m)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
S="$ROOT/Sources/SpaceHUD"; T="$ROOT/tools/theme-preview"; B="$ROOT/build/docs-images"; OUT="$ROOT/docs/images"
mkdir -p "$B" "$OUT"
FLAGS=(-O -target "$ARCH-apple-macosx14.0" -framework AppKit -framework SwiftUI)
COMMON=("$S/Localization.swift" "$S/SpaceMonitor.swift" "$S/SpacePredictor.swift" "$S/SpaceNames.swift" "$S/SettingsStore.swift" "$S/HUDView.swift" "$T/stub.swift")
swiftc "${FLAGS[@]}" "${COMMON[@]}" "$ROOT/tools/docs-images/main.swift" -o "$B/docs-images"
swiftc "${FLAGS[@]}" "${COMMON[@]}" "$S/SettingsWindowController.swift" "$T/settings/main.swift" -o "$B/settings"
SPACEHUD_LPROJ="$ROOT/Resources/en.lproj" "$B/docs-images" "$OUT"
SPACEHUD_LPROJ="$ROOT/Resources/en.lproj" "$B/settings" "$OUT/settings-en.png" 3
SPACEHUD_LPROJ="$ROOT/Resources/ko.lproj" "$B/settings" "$OUT/settings-ko.png" 3
ls -la "$OUT"
