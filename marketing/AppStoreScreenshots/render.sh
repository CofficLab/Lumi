#!/bin/zsh
# Render Lumi App Store posters (9 languages).
# Poster sources live in ../src; outputs are written next to this script.
#   mac-<lang>/   2880 × 1800   (Mac 16:10, rendered at 2× from a 1440 × 900 canvas)
# <lang> is one of hans hant ja en es de fr pt ko.
set -euo pipefail

cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
# Isolated profile so renders don't collide with a running Chrome instance.
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT

render() {
  local name="$1" lang="$2"
  mkdir -p "mac-$lang"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --user-data-dir="$PROFILE" --no-first-run --no-default-browser-check \
    --force-device-scale-factor=2 --window-size=1440,900 \
    --virtual-time-budget=4000 \
    --screenshot="mac-$lang/${name}.png" \
    "file://$PWD/../src/$lang/mac/${name}.html" 2>/dev/null
}

posters=(01-workspace 02-agent-coding 03-developer-layout 04-system-tools 05-database-tools 06-model-settings)
langs=(hans hant ja en es de fr pt ko)

for lang in $langs; do
  for name in $posters; do
    render "$name" "$lang"
    echo "rendered mac-$lang/${name}.png"
  done
done
