#!/bin/zsh
# Run only the changed feature's existing smoke-test functions. No APK export.
set -euo pipefail
project="${0:A:h:h}"
godot="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
scope="${1:-}"
case "$scope" in
  p2|p4|p4-ring|graphics|ui) ;;
  *) print -u2 'Usage: test_mobile_focused.sh {p2|p4|p4-ring|graphics|ui} [--english]'; exit 2 ;;
esac
(( $# <= 2 )) || { print -u2 'Too many arguments'; exit 2; }
language=zh
language_args=()
case "${2:-}" in
  '') ;;
  --english) language=en; language_args+=(--english-ui) ;;
  *) print -u2 'Expected --english'; exit 2 ;;
esac
out="$project/build/android/focused-$scope-$language"
mkdir -p "$out"
version="$("$godot" --headless --version)"
[[ "$version" == 4.3.stable* ]] || { print -u2 'Expected Godot 4.3 stable'; exit 1; }
zsh "$project/tools/prepare_chinese_font.sh"
"$godot" --headless --path "$project" --editor --import > "$out/import.log" 2>&1
if grep -En 'Parse Error|Failed to load script|SCRIPT ERROR' "$out/import.log"; then
  print -u2 'Import has script errors.'; exit 1
fi
"$godot" --headless --path "$project" --fixed-fps 60 --quit-after 3600 --script "$project/tools/mobile_ui_smoke.gd" -- --mobile-ui --mobile-ui-smoke "--focus=$scope" "${language_args[@]}" 2>&1 | tee "$out/smoke.log"
grep -Fq "FOCUSED_SMOKE_SCOPE: $scope" "$out/smoke.log" || { print -u2 'Expected focused test scope was not executed.'; exit 1; }
python3 "$project/tools/check_headless_smoke.py" "$out/smoke.log"
