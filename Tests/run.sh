#!/bin/bash
# Comprova la protecció de fotos (PhotoGuard) amb camins i carpetes d'exemple. Ús: bash Tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src" "$WORK/t/clean" "$WORK/t/withphoto/sub" "$WORK/t/lib.photoslibrary"
echo x > "$WORK/t/clean/a.txt"; echo x > "$WORK/t/withphoto/sub/IMG.HEIC"
cp Sources/Neteja/*.swift "$WORK/src/"; cp -R Sources/Neteja/Views "$WORK/src/"; rm "$WORK/src/NetejaApp.swift"
cp Tests/PhotoGuardCheck.swift "$WORK/src/"
find "$WORK/src" -name '*.swift' -print0 | xargs -0 swiftc -O -target arm64-apple-macos13.0 -swift-version 5 \
  -parse-as-library -module-name Neteja -o "$WORK/check"
OUT="$("$WORK/check" "$WORK/t")"
echo "$OUT"
echo "$OUT" | grep -q "selfTest true"
echo "$OUT" | grep -q "^clean OK"
echo "$OUT" | grep -q "^withphoto conté fotos"
echo "$OUT" | grep -q "^lib.photoslibrary és una foto"
echo "$OUT" | grep -q "^/Documents/a.png true"
echo "$OUT" | grep -q "^UserFiles.canTrash ~/Pictures/Photos Library false"
echo "✓ PhotoGuard bloqueja fotos, vídeos i fototeques"
