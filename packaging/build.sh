#!/bin/bash
# Builds dist/Searoom.app and dist/Searoom-<version>-<arch>.dmg.
# With SIGN_IDENTITY="Developer ID Application: ..." the app is signed for notarization; without it, with the certificate
# from local-cert.sh if there is one, otherwise ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

# Optimized for size: the disk is what a check waits for, so faster code would change nothing.
swift build -c release -Xswiftc -Osize
version=$(.build/release/Searoom --version)
mkdir -p build dist
[[ -f build/Searoom.icns ]] || swift packaging/icon.swift build/Searoom.icns

app=dist/Searoom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Searoom "$app/Contents/MacOS/Searoom"
strip -x "$app/Contents/MacOS/Searoom"
cp build/Searoom.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.searoom</string>
  <key>CFBundleName</key><string>Searoom</string>
  <key>CFBundleDisplayName</key><string>Searoom</string>
  <key>CFBundleExecutable</key><string>Searoom</string>
  <key>CFBundleIconFile</key><string>Searoom</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# packaging/.local-cert can name another certificate of yours; git ignores it.
local_cert=$(cat packaging/.local-cert 2>/dev/null || echo "Searoom Local Signing")
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
elif security find-certificate -c "$local_cert" >/dev/null 2>&1; then
  codesign --force --sign "$local_cert" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Searoom.app"
ln -s /Applications "$stage/Applications"
dmg="dist/Searoom-$version-$(uname -m).dmg"
rm -f "$dmg"
hdiutil create -quiet -volname Searoom -srcfolder "$stage" -format ULFO "$dmg"
echo "$dmg"
