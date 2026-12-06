#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
working="$(mktemp -d)"
trap 'rm -rf "$working"' EXIT
xcodebuild -project RadarBeta.xcodeproj -scheme RadarBeta -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$working/DerivedData" CODE_SIGNING_ALLOWED=NO build
app="$working/DerivedData/Build/Products/Debug-iphonesimulator/RadarBeta.app"
device="$(xcrun simctl list devices available --json | python3 -c \
  'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(x["udid"] for r,g in sorted(d.items(),reverse=True) if ".iOS-" in r for x in g if x["name"].startswith("iPhone") and x["isAvailable"]))')"
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
xcrun simctl install "$device" "$app"
mkdir -p screenshots
bundle=dev.joel.betaradar
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")"
xcrun simctl launch "$device" "$bundle"
sleep 4
xcrun simctl io "$device" screenshot screenshots/00-onboarding.png
xcrun simctl launch --terminate-running-process "$device" "$bundle" -radar.onboarded YES -radar.seenRelease 1.3
sleep 4
xcrun simctl io "$device" screenshot screenshots/01-whats-new.png
xcrun simctl launch --terminate-running-process "$device" "$bundle" -radar.onboarded YES -radar.seenRelease "$version"
sleep 5
xcrun simctl io "$device" screenshot screenshots/02-dashboard.png
xcrun simctl launch --terminate-running-process "$device" "$bundle" -radar.onboarded YES -radar.seenRelease "$version" --smoke-live
sleep 5
xcrun simctl io "$device" screenshot screenshots/03-live.png
xcrun simctl launch --terminate-running-process "$device" "$bundle" -radar.onboarded YES -radar.seenRelease "$version" --smoke-detail
sleep 5
xcrun simctl io "$device" screenshot screenshots/04-history.png
