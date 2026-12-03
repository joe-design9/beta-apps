#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodebuild >/dev/null || { echo "Xcode 26+ on macOS is required."; exit 1; }
bash scripts/test-availability.sh
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcodebuild -project RadarBeta.xcodeproj -scheme RadarBeta -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$scratch/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
mkdir -p "$scratch/Payload" dist
cp -R "$scratch/DerivedData/Build/Products/Release-iphoneos/RadarBeta.app" "$scratch/Payload/"
test -f "$scratch/Payload/RadarBeta.app/Catalog.json"
test -x "$scratch/Payload/RadarBeta.app/RadarBeta"
out="$PWD/dist/BetaRadar-unsigned.ipa"
rm -f "$out"
(cd "$scratch"; zip -qyr "$out" Payload)
unzip -tq "$out"
