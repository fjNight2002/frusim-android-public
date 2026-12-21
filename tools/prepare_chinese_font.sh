#!/bin/zsh
# Normal macOS Terminal: obtain the official OFL font once and cache it.
# Optional arguments allow using a manually downloaded source font/license.
set -euo pipefail
project="${0:A:h:h}"
cache="$project/build/font-cache"
mkdir -p "$cache"
source_font="$cache/NotoSansCJKsc-Regular.otf"
source_license="$cache/OFL.txt"
if (( $# == 2 )); then
  [[ -s "$1" && -s "$2" ]] || { print -u2 'Both the original font and license files must exist.'; exit 1; }
  [[ "$1" -ef "$source_font" ]] || cp "$1" "$source_font"
  [[ "$2" -ef "$source_license" ]] || cp "$2" "$source_license"
elif (( $# == 0 )); then
  base='https://raw.githubusercontent.com/notofonts/noto-cjk/Sans2.004/Sans'
  if [[ ! -s "$source_font" ]]; then
    curl -fL --retry 2 "$base/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf" -o "$source_font.tmp"
    mv "$source_font.tmp" "$source_font"
  fi
  if [[ ! -s "$source_license" ]]; then
    curl -fL --retry 2 "$base/LICENSE" -o "$source_license.tmp"
    mv "$source_license.tmp" "$source_license"
  fi
else
  print -u2 'Usage: prepare_chinese_font.sh [original-font.otf OFL.txt]'
  exit 2
fi
if python3 -c 'import fontTools' >/dev/null 2>&1; then
  font_python=python3
else
  if [[ ! -x "$cache/venv/bin/python" ]]; then
    python3 -m venv "$cache/venv"
  fi
  font_python="$cache/venv/bin/python"
  if ! "$font_python" -c 'import fontTools' >/dev/null 2>&1; then
    "$font_python" -m pip install 'fonttools==4.55.3'
  fi
fi
"$font_python" "$project/tools/subset_chinese_font.py" "$source_font" "$source_license"
