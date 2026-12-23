#!/bin/sh
# Renders design/og-card.html to website/og.png (1200x630) with Chrome, in a throwaway profile.
set -eu
cd "$(dirname "$0")/.."
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu \
  --no-first-run --user-data-dir="$PROFILE" --allow-file-access-from-files --hide-scrollbars \
  --force-device-scale-factor=1 --window-size=1200,630 --virtual-time-budget=3000 \
  --screenshot="$PWD/website/og.png" "file://$PWD/design/og-card.html"
