#!/bin/bash
# Gera "dist/HOTA Updater.app" e "dist/HOTA-Updater.dmg".
#
#   ./build_app.sh                                  # assinatura local (ad-hoc)
#   SIGN_ID="Developer ID Application: Nome (TEAMID)" ./build_app.sh   # para distribuir
#
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="HOTA Updater"
BUNDLE_ID="${BUNDLE_ID:-io.github.fpvnicolas-byte.hota-updater}"
VERSION="${VERSION:-1.1.0}"
SIGN_ID="${SIGN_ID:--}"

# Universal (Apple Silicon + Intel) exige o Xcode completo; sem ele, compila só para este Mac.
if swift build -c release --arch arm64 --arch x86_64 2>/dev/null; then
    BIN=".build/apple/Products/Release/HotaUpdater"
    ARCH_NOTE="universal (Apple Silicon + Intel)"
else
    swift build -c release
    BIN=".build/release/HotaUpdater"
    ARCH_NOTE="SÓ $(uname -m) — para universal instale o Xcode e rode: sudo xcode-select -s /Applications/Xcode.app"
fi

APP="dist/$APP_NAME.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HotaUpdater"

# Ícone: Resources/AppIcon.png (1024 px) -> AppIcon.icns
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>HotaUpdater</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF

if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi

# DMG com atalho para a pasta Aplicativos
DMG="dist/HOTA-Updater.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
if [ "$SIGN_ID" != "-" ]; then
    codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
fi

echo
echo "App: $APP"
echo "DMG: $DMG"
echo "Arquitetura: $ARCH_NOTE"
if [ "$SIGN_ID" = "-" ]; then
    echo "Assinatura: local (ad-hoc). Em outros Macs o Gatekeeper vai bloquear a primeira abertura."
else
    echo "Assinatura: $SIGN_ID. Falta notarizar:"
    echo "  xcrun notarytool submit \"$DMG\" --keychain-profile SEU_PERFIL --wait"
    echo "  xcrun stapler staple \"$DMG\""
fi
