#!/usr/bin/env bash
# Build FilmCan's Blackmagic RAW still helper and install it where FilmCan looks for it.
# Adapted from AlphaReplica's Plugins/braw/build.sh (MIT, see LICENSE in this folder).
#   1. Download the free Blackmagic RAW SDK from blackmagicdesign.com (Support › Blackmagic RAW)
#      and install it; by default it lands in /Applications/Blackmagic RAW/Blackmagic RAW SDK.
#   2. Install Apple's command line tools (xcode-select --install) if clang++ is missing.
#   3. ./build.sh            (or BRAW_SDK=/path/to/Blackmagic\ RAW\ SDK/Mac ./build.sh)
# The SDK is not part of FilmCan: it stays on your Mac, under Blackmagic Design's licence.
set -euo pipefail
cd "$(dirname "$0")"
SDK="${BRAW_SDK:-/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac}"
[ -f "$SDK/Include/BlackmagicRawAPI.h" ] || { echo "Blackmagic RAW SDK not found at $SDK (set BRAW_SDK)"; exit 1; }
DEST="${TOOL_DIR:-$HOME/Library/Application Support/FilmCan/Tools/braw-still}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
clang++ -std=c++17 -fobjc-arc -O2 -arch arm64 -arch x86_64 \
  -I "$SDK/Include" main.mm "$SDK/Include/BlackmagicRawAPIDispatch.cpp" \
  -framework Foundation -framework CoreGraphics -framework ImageIO -framework CoreFoundation \
  -o "$WORK/braw-still"
mkdir -p "$DEST"   # only once it built: a failed build leaves no empty folder behind
cp "$WORK/braw-still" LICENSE "$DEST/"
# FilmCan refuses a helper other users can change.
chmod 755 "$DEST/braw-still"
# The SDK's libraries next to the helper, so it does not depend on where the SDK is installed.
rm -rf "$DEST/Libraries" && cp -R "$SDK/Libraries" "$DEST/Libraries"
echo "Installed in $DEST"
"$DEST/braw-still" 2>&1 | head -1 || true
