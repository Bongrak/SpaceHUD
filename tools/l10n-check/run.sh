#!/bin/bash
# UI 문구 표가 소스와 맞는지 본다(빠진 한국어, 남는 줄, %d·%@ 짝).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
python3 "$ROOT/tools/l10n-check/check.py" "$ROOT"
