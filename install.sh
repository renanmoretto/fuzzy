#!/bin/bash
set -euo pipefail

URL="https://github.com/renanmoretto/fuzzy/releases/latest/download/Fuzzy.zip"

log() { echo "==> $*"; }
fail() { echo "error: $*" >&2; exit 1; }

[ "$(uname -m)" = "arm64" ] || fail "Fuzzy needs a Mac with Apple Silicon (M1 or later)."
version=$(sw_vers -productVersion)
[ "${version%%.*}" -ge 15 ] || fail "Fuzzy needs macOS 15 or later. This Mac has macOS $version."

DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

log "Downloading Fuzzy"
curl -fL --progress-bar "$URL" -o "$tmp/Fuzzy.zip" || fail "Download failed. Check your internet connection and try again."
ditto -x -k "$tmp/Fuzzy.zip" "$tmp"
[ -d "$tmp/Fuzzy.app" ] || fail "The download did not contain Fuzzy.app."

if pgrep -x Fuzzy >/dev/null; then
    log "Closing the running Fuzzy"
    osascript -e 'quit app "Fuzzy"' >/dev/null 2>&1 || true
    sleep 2
fi

log "Installing to $DEST"
rm -rf "$DEST/Fuzzy.app"
ditto "$tmp/Fuzzy.app" "$DEST/Fuzzy.app"

log "Opening Fuzzy"
open "$DEST/Fuzzy.app"
log "Done. Allow microphone access when macOS asks."
