#!/bin/bash
# letitcook installer.
#   curl -fsSL https://letitcook.app/install.sh | bash
#
# What it does (read it before running — that's the point):
#   1. Downloads the latest LetItCook.zip and its SHA-256 checksum from GitHub Releases,
#      where it was built from the public source by GitHub Actions.
#   2. Refuses to continue if the checksum doesn't match or the code signature is broken.
#   3. Copies LetItCook.app to /Applications and opens it.
# It does NOT use sudo or change any system setting. The app explains its one permission
# and asks for it separately, after you've read what it does.
#
# Options:  LETITCOOK_VERSION=v0.1.0 to install a specific release.
set -euo pipefail

REPO="ayushbhargava220/letitcook-app"
APP="LetItCook"
DEST="/Applications/$APP.app"

say()  { printf '\033[1m→\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m✓\033[0m %s\n' "$*"; }
fail() { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "letitcook is a macOS app."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[[ "$MAJOR" -ge 14 ]] || fail "letitcook needs macOS 14 (Sonoma) or later. You have $(sw_vers -productVersion)."

if [[ -n "${LETITCOOK_VERSION:-}" ]]; then
  BASE="https://github.com/$REPO/releases/download/$LETITCOOK_VERSION"
else
  BASE="https://github.com/$REPO/releases/latest/download"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say "Downloading letitcook…"
curl -fsSL --proto '=https' --tlsv1.2 "$BASE/$APP.zip" -o "$TMP/$APP.zip" || fail "Download failed. Check your connection and try again."
curl -fsSL --proto '=https' --tlsv1.2 "$BASE/$APP.zip.sha256" -o "$TMP/$APP.zip.sha256" || fail "Couldn't download the checksum."

say "Checking the download is intact…"
EXPECTED="$(awk '{print $1}' "$TMP/$APP.zip.sha256")"
ACTUAL="$(shasum -a 256 "$TMP/$APP.zip" | awk '{print $1}')"
[[ -n "$EXPECTED" && "$EXPECTED" == "$ACTUAL" ]] || fail "Checksum mismatch. The download may be corrupted or tampered with. Nothing was installed."
ok "SHA-256 $ACTUAL"

ditto -x -k "$TMP/$APP.zip" "$TMP/unpacked"
[[ -d "$TMP/unpacked/$APP.app" ]] || fail "The download doesn't contain $APP.app. Nothing was installed."
codesign --verify --deep --strict "$TMP/unpacked/$APP.app" 2>/dev/null || fail "The app's code signature is broken. Nothing was installed."
ok "Code signature intact"

if [[ -d "$DEST" ]]; then
  say "Updating existing letitcook…"
  pkill -x "$APP" 2>/dev/null || true
  sleep 1
  rm -rf "$DEST"
fi
ditto "$TMP/unpacked/$APP.app" "$DEST"
# Downloads made with curl aren't quarantined; this only clears a flag if one is present.
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
ok "Installed to $DEST"

open "$DEST"
echo
ok "letitcook is running. Look for the laptop icon in your menu bar."
echo "   Setup will explain the one permission it needs before asking for it."
echo "   To uninstall: letitcook › Settings › Privacy & Security › Remove everything, then delete the app."
