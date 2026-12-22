#!/bin/bash
# Builds Refill.app for Apple silicon and Intel and packs each into a disk image.
# Usage: scripts/build.sh [arm64|x86_64 ...]     (default: both, side by side)
# Set SIGN_IDENTITY to a "Developer ID Application" name to sign for real; the default is ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(cat VERSION)
SDK=$(xcrun --sdk macosx --show-sdk-version)
IDENTITY=${SIGN_IDENTITY:--}
ARCHS=("$@"); [ $# -gt 0 ] || ARCHS=(arm64 x86_64)
mkdir -p build dist

swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns

build_one() {
  local arch=$1 work="build/$1" app="build/$1/Refill.app" label=Apple-silicon
  [ "$arch" = x86_64 ] && label=Intel
  # Separate scratch folders let both builds run at once.
  swift build -c release --arch "$arch" --scratch-path "$work/swiftpm" --product Refill
  local bin; bin=$(swift build -c release --arch "$arch" --scratch-path "$work/swiftpm" --show-bin-path)

  rm -rf "$app" "$work/dmg"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/dmg"
  cp "$bin/Refill" "$app/Contents/MacOS/"
  strip -x "$app/Contents/MacOS/Refill"
  # SwiftPM records the deployment target as the SDK version too. macOS reads that field to decide
  # whether an app gets current behavior, Liquid Glass included, so write the SDK really used.
  vtool -set-build-version macos 13.0 "$SDK" -replace -output "$app/Contents/MacOS/Refill" "$app/Contents/MacOS/Refill" 2>/dev/null
  cp build/AppIcon.icns "$app/Contents/Resources/"
  sed "s/VERSION/$VERSION/" Resources/Info.plist > "$app/Contents/Info.plist"

  if [ "$IDENTITY" = "-" ]; then codesign --force --sign - "$app"
  else codesign --force --options runtime --timestamp --sign "$IDENTITY" "$app"; fi
  codesign --verify --strict "$app"

  cp -R "$app" "$work/dmg/"
  ln -s /Applications "$work/dmg/Applications"
  hdiutil create -quiet -ov -volname Refill -srcfolder "$work/dmg" -format UDZO "dist/Refill-$label.dmg"
  echo "Built dist/Refill-$label.dmg"
}

pids=()
for arch in "${ARCHS[@]}"; do build_one "$arch" & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid"; done
