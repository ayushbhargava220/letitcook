#!/bin/bash
# Builds LetItCook.app with only Apple's Command Line Tools (no Xcode needed).
# Beta mode: ad-hoc signed, sudoers setup. Usage:  ./build.sh            -> build/LetItCook.app
#                                                  ./build.sh install    -> also copies to /Applications and opens it
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="LetItCook"
BUNDLE_ID="com.letitcook.app"
VERSION="${VERSION:-0.1.0}"
MIN_MACOS="14.0"
ARCH="$(uname -m)"                      # arm64 (Apple Silicon) or x86_64 (Intel)
OUT="build"
APP="$OUT/$APP_NAME.app"

command -v swiftc >/dev/null || { echo "swiftc not found. Run: xcode-select --install"; exit 1; }
echo "→ Swift: $(swiftc --version 2>&1 | head -n 1)"
echo "→ Building for $ARCH, macOS $MIN_MACOS+"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 1. Compile the app (App + Shared sources). Errors appear here.
#    UNIVERSAL=1 builds for both Apple Silicon and Intel (used for public releases).
compile() {  # $1 = arch, $2 = output path
  swiftc \
    -O \
    -parse-as-library \
    -target "$1-apple-macos$MIN_MACOS" \
    -module-name "$APP_NAME" \
    -o "$2" \
    App/*.swift Shared/*.swift
}
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  echo "→ Universal build (arm64 + x86_64)"
  compile arm64 "$OUT/$APP_NAME-arm64"
  compile x86_64 "$OUT/$APP_NAME-x86_64"
  lipo -create -output "$APP/Contents/MacOS/$APP_NAME" "$OUT/$APP_NAME-arm64" "$OUT/$APP_NAME-x86_64"
  rm -f "$OUT/$APP_NAME-arm64" "$OUT/$APP_NAME-x86_64"
else
  compile "$ARCH" "$APP/Contents/MacOS/$APP_NAME"
fi

# 2. Resources
cp App/Resources/letitcook-hook.sh "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/letitcook-hook.sh"

# 3. Info.plist
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>letitcook</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 letitcook</string>
</dict>
</plist>
PLIST

# 4. Ad-hoc sign (required to run on Apple Silicon; no Apple account needed)
codesign --force --sign - --options runtime --timestamp=none "$APP"
echo "✓ Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x "$APP_NAME" 2>/dev/null || true
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" /Applications/
  echo "✓ Installed to /Applications/$APP_NAME.app"
  open "/Applications/$APP_NAME.app"
  echo "→ Look for the laptop icon in your menu bar."
fi
