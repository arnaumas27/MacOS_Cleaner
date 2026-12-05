#!/bin/bash
# Compila Neteja i crea Neteja.app. Ús: ./build.sh            -> build/Neteja.app
#                                       ./build.sh --install  -> també la copia a /Applications
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v swift >/dev/null 2>&1; then
  echo "Falten les eines de desenvolupament d'Apple. Executa:  xcode-select --install"
  exit 1
fi

APP_NAME="Neteja"
BUNDLE_ID="io.github.arnaumas27.neteja"
# Fitxers temporals de compilació fora d'iCloud Drive (no volem sincronitzar-los ni omplir el disc del projecte).
SCRATCH="$HOME/.neteja-build"
OUT="build/$APP_NAME.app"

# Traduccions: comprova que no en falti cap i regenera Resources/<idioma>.lproj.
if command -v python3 >/dev/null 2>&1; then
  python3 Tools/strings.py
fi

echo "▸ Compilant (release, Apple Silicon)…"
# Compilem amb swiftc directament (no amb `swift build`): així no depenem de SwiftPM, que falla si
# les Command Line Tools tenen fitxers vells barrejats. Copiem les fonts fora d'iCloud Drive perquè
# swiftc no es queixi que "s'han modificat durant la compilació".
SRC="$SCRATCH/src"
rm -rf "$SRC"; mkdir -p "$SRC"
cp -R Sources/Neteja/. "$SRC/"
BIN="$SCRATCH/$APP_NAME"
find "$SRC" -name '*.swift' -print0 | xargs -0 swiftc -O -wmo -target arm64-apple-macos13.0 -swift-version 5 \
  -parse-as-library -module-name "$APP_NAME" -o "$BIN"

echo "▸ Creant $OUT…"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/$APP_NAME"

if [ -f Resources/AppIcon.png ] && command -v iconutil >/dev/null 2>&1; then
  ICONSET="$SCRATCH/AppIcon.iconset"
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns"
fi

# Textos traduïts (macOS tria l'idioma del sistema; si no hi és, fa servir l'anglès).
for LPROJ in Resources/*.lproj; do
  cp -R "$LPROJ" "$OUT/Contents/Resources/"
done
LOCALIZATIONS=$(for LPROJ in Resources/*.lproj; do printf '<string>%s</string>' "$(basename "$LPROJ" .lproj)"; done)

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>$LOCALIZATIONS</array>
  <key>CFBundleAllowMixedLocalizations</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Neteja asks the Finder to empty the Trash when you tell it to.</string>
</dict>
</plist>
PLIST

# Signatura local (ad hoc). Abans es treuen els atributs estesos (iCloud i el Finder n'hi posen) perquè no la facin fallar.
xattr -cr "$OUT"
codesign --force --sign - "$OUT"
codesign --verify --strict "$OUT"
echo "✓ Fet: $OUT"

if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$OUT" /Applications/
  echo "✓ Instal·lada a /Applications/$APP_NAME.app"
fi
