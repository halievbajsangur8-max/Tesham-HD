#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?test, release or testflight}
: "${BUNDLE_ID:?Missing bundle identifier}"
mkdir -p build/reports
reports="$PWD/build/reports"
exec > >(tee "$reports/pipeline.log") 2>&1
case "$mode" in
  test) number=1 ;;
  release) number=${BUILD_NUMBER:?Missing Codemagic build number} ;;
  testflight)
    : "${APP_STORE_APPLE_ID:?Set numeric Apple ID in lume_app_store}"
    [[ "$APP_STORE_APPLE_ID" =~ ^[0-9]+$ ]] || exit 2
    previous=$(app-store-connect get-latest-build-number "$APP_STORE_APPLE_ID" --platform IOS --all-versions)
    number=$(python3 ci/next_number.py "$previous")
    ;;
  *) exit 2 ;;
esac
xcodebuild -version | tee "$reports/version.txt"
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
echo "iOS SDK $sdk" | tee -a "$reports/version.txt"
if (( ${sdk%%.*} < 26 )); then echo 'iOS 26 SDK or newer required'; exit 1; fi
generator=2.49.1
digest=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
curl -fsSL --retry 3 "https://github.com/yonaskolb/XcodeGen/releases/download/$generator/xcodegen.zip" -o build/xcodegen.zip
echo "$digest  build/xcodegen.zip" | shasum -a 256 -c -
unzip -qo build/xcodegen.zip -d build
echo "XcodeGen $generator" | tee -a "$reports/version.txt"
python3 - "$number" "$BUNDLE_ID" <<'PY'
import re,sys,pathlib
number,bundle=sys.argv[1:]
if not re.fullmatch(r"[1-9][0-9]*",number) or not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+",bundle):
    sys.exit("Invalid build number or bundle identifier")
spec=pathlib.Path("project.yml").read_text()
assert spec.count('CURRENT_PROJECT_VERSION: "1"') == 1
assert spec.count('PRODUCT_BUNDLE_IDENTIFIER: com.lumebeauty.app') == 3
spec=spec.replace('CURRENT_PROJECT_VERSION: "1"', f'CURRENT_PROJECT_VERSION: "{number}"')
pathlib.Path("ci.generated.yml").write_text(spec.replace("com.lumebeauty.app",bundle))
PY
build/xcodegen/bin/xcodegen generate --spec ci.generated.yml
project=LumeBeauty.xcodeproj
scheme=LumeBeauty
test -s "$project/xcshareddata/xcschemes/$scheme.xcscheme"
args=(-project "$project" -scheme "$scheme")
xcodebuild -list -project "$project"
xcodebuild "${args[@]}" -resolvePackageDependencies
xcodebuild "${args[@]}" -configuration Release -destination 'generic/platform=iOS' -showBuildSettings > "$reports/settings.log"
grep -E '^ +((MARKETING_VERSION|CURRENT_PROJECT_VERSION|PRODUCT_BUNDLE_IDENTIFIER) = )' "$reports/settings.log" | tee -a "$reports/version.txt"
if [[ "$mode" == test ]]; then
    xcodebuild "${args[@]}" -configuration Release -destination 'generic/platform=iOS' \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= build | tee "$reports/unsigned-release.log"
    id=$(xcrun simctl list devices available -j | python3 ci/select_simulator.py)
    result="$reports/Tests.xcresult"
    trap 'if [[ -d "$result" ]]; then ditto -c -k --keepParent "$result" "$result.zip"; fi' EXIT
    xcodebuild "${args[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$id" \
      -parallel-testing-enabled NO -resultBundlePath "$result" \
      CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test | tee "$reports/test.log"
else
    xcode-project use-profiles
    xcode-project build-ipa --project "$project" --scheme "$scheme" --config Release \
      --archive-directory "$PWD/build/ios/xcarchive" --ipa-directory "$PWD/build/ios/ipa"
    archives=(build/ios/xcarchive/*.xcarchive)
    ipas=(build/ios/ipa/*.ipa)
    test -s "${ipas[0]}"
    symbols="${archives[0]}/dSYMs"
    test -d "$symbols/LumeBeauty.app.dSYM"
    ditto -c -k --keepParent "$symbols" "$reports/LumeBeauty.dSYM.zip"
    unzip -p "${ipas[0]}" Payload/LumeBeauty.app/Info.plist > "$reports/Info.plist"
    test "$(plutil -extract CFBundleVersion raw "$reports/Info.plist")" = "$number"
    test "$(plutil -extract CFBundleIdentifier raw "$reports/Info.plist")" = "$BUNDLE_ID"
fi
