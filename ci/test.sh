#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild -version
plutil -lint App/Info.plist App/PrivacyInfo.xcprivacy TeshamHD.xcodeproj/project.pbxproj
device="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
entries = []
for runtime, group in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(v) for v in runtime.split(".iOS-")[-1].split("-") if v.isdigit())
    if not version or version[0] < 17:
        continue
    for device in group:
        if device["name"].startswith("iPhone") and device.get("isAvailable",True):
            entries.append((version,device.get("state")=="Booted",device["name"],device["udid"]))
if not entries:
    sys.exit("Install an iOS 17 or newer simulator with an iPhone device.")
print(max(entries)[-1])
')"
result="build/Test-$(date +%s).xcresult"
xcodebuild test -project TeshamHD.xcodeproj -scheme TeshamHD \
    -configuration Debug -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath "build/DerivedData" -resultBundlePath "$result" \
    -parallel-testing-enabled NO 2>&1 | tee build/xcodebuild.log
app="build/DerivedData/Build/Products/Debug-iphonesimulator/TeshamHD.app"
ditto -c -k --keepParent "$app" build/TeshamHD-Simulator.zip
xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")"
xcrun simctl launch "$device" "$bundle"
sleep 3
xcrun simctl io "$device" screenshot build/TeshamHD-Home.png
