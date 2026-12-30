#!/bin/bash
# Compile DamaNTFS.app (signature locale, aucun compte developpeur).
set -euo pipefail
cd "$(dirname "$0")"
APP="build/DamaNTFS.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swift build -c release
BIN=""
while IFS= read -r candidat; do
  if [ -x "$candidat" ] && [ ! -d "$candidat" ]; then
    BIN="$candidat"
    break
  fi
done < <(find .build -type f -name DamaNTFS 2>/dev/null)
if [ -z "$BIN" ]; then
  echo "Binaire introuvable dans .build" >&2
  exit 1
fi
cp "$BIN" "$APP/Contents/MacOS/DamaNTFS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>DamaNTFS</string>
  <key>CFBundleIdentifier</key><string>local.theo.damantfs</string>
  <key>CFBundleName</key><string>DamaNTFS</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.5</string>
  <key>CFBundleVersion</key><string>5</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "OK : $PWD/$APP"
