#!/bin/bash
set -euo pipefail
TEST_ROOT="$RUNNER_TEMP/nurturia-integration"
mkdir -p "$TEST_ROOT"
cp -R PlantCare PlantCare.xcodeproj NurturiaWidgets "$TEST_ROOT/"
# Keep the simulator harness isolated from the real app and widget group.
python3 - "$TEST_ROOT/PlantCare.xcodeproj/project.pbxproj" <<'PY'
import pathlib, sys, re
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = re.sub(r"CODE_SIGN_ENTITLEMENTS = [^;]+; ", "", s)
s = s.replace("PRODUCT_BUNDLE_IDENTIFIER = com.talhaates.nurturia.widgets;", "PRODUCT_BUNDLE_IDENTIFIER = com.talhaates.nurturia.citest.widgets;")
s = s.replace("PRODUCT_BUNDLE_IDENTIFIER = com.talhaates.nurturia;", "PRODUCT_BUNDLE_IDENTIFIER = com.talhaates.nurturia.citest;")
p.write_text(s)
PY
cp Tests/StoreIntegrationApp.swift "$TEST_ROOT/PlantCare/App.swift"
DEVICE=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; candidates=[x["udid"] for k,v in sorted(d.items(),reverse=True) if "iOS" in k for x in v if x["name"].startswith("iPhone")]; print(candidates[0]) if candidates else sys.exit("No available iPhone simulator")')
xcrun simctl boot "$DEVICE" || xcrun simctl list devices | grep "$DEVICE"
xcrun simctl bootstatus "$DEVICE" -b
xcodebuild -project "$TEST_ROOT/PlantCare.xcodeproj" -scheme PlantCare -configuration Release -sdk iphonesimulator -destination "id=$DEVICE" -derivedDataPath "$TEST_ROOT/build" CODE_SIGNING_ALLOWED=NO build > "$RUNNER_TEMP/integration-build.log" 2>&1 || { tail -100 "$RUNNER_TEMP/integration-build.log"; exit 1; }
APP="$TEST_ROOT/build/Build/Products/Release-iphonesimulator/PlantCare.app"
xcrun simctl uninstall "$DEVICE" com.talhaates.nurturia.citest || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch "$DEVICE" com.talhaates.nurturia.citest
CONTAINER=$(xcrun simctl get_app_container "$DEVICE" com.talhaates.nurturia.citest data)
REPORT="$CONTAINER/Documents/store-test-result.txt"
for i in $(seq 1 60); do
  if [ -f "$REPORT" ]; then cat "$REPORT"; grep -q '^PASS:' "$REPORT"; exit $?; fi
  sleep 1
done
echo "Simulator integration report not produced"; exit 1
