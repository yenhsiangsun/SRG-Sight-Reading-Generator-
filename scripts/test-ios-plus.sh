#!/usr/bin/env bash
set -euo pipefail

output="$PWD/build/ios/plus-review/${TONECRAFT_DEVICE_FAMILY:-iphone}"
mkdir -p "$output"
xcrun simctl list devices available --json > "$output/devices.json"
udid="$(python3 - "$output/devices.json" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1]))["devices"]
preferred = ["com.apple.CoreSimulator.SimRuntime.iOS-26-2", "com.apple.CoreSimulator.SimRuntime.iOS-26-1"]
import os
family = os.environ.get('TONECRAFT_DEVICE_FAMILY', 'iphone')
names = ['iPad Air 11-inch (M3)', 'iPad Air 11-inch (M2)', 'iPad (A16)'] if family == 'ipad' else ['iPhone 17 Pro Max', 'iPhone 17 Pro', 'iPhone 16 Pro', 'iPhone 17']
for runtime in dict.fromkeys(preferred + list(devices)):
    if runtime not in devices:
        continue
    for device in sorted(devices[runtime], key=lambda item: names.index(item['name']) if item['name'] in names else len(names)):
        if device.get("isAvailable") and ((family == "iphone" and device["name"] in ("iPhone 17 Pro Max", "iPhone 17 Pro", "iPhone 16 Pro", "iPhone 17")) or (family == "ipad" and "iPad" in device["name"])):
            print(device["udid"])
            raise SystemExit
PY
)"
if [[ -z "$udid" ]]; then
  echo "No supported iPhone Simulator available"
  exit 1
fi

# Match the app icon normalization performed by the signed iOS workflow.
sips --resampleHeightWidth 1024 1024 ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png
xcrun simctl bootstatus "$udid" -b || exit 23
xcrun simctl status_bar "$udid" override --time '9:41' --batteryState discharging --batteryLevel 100 || true
xcrun simctl spawn "$udid" log stream --style compact --level debug \
  --predicate '(process == "App" OR process == "storekitd")' > "$output/native-app.log" 2>&1 &
store_log_pid=$!
trap 'kill "$store_log_pid" 2>/dev/null || true' EXIT

status=0
testing_args=("-parallel-testing-enabled" "NO")
if [[ "${TONECRAFT_RECOVERY_ONLY:-0}" = 1 ]]; then
  testing_args+=("-only-testing:CaptureUITests/CaptureUITests/testCancelledPurchaseCanBeRetried")
  testing_args+=("-only-testing:CaptureUITests/CaptureUITests/testPurchaseNetworkFailureCanBeRetried")
fi
xcodebuild test -project ios/App/App.xcodeproj -scheme TonecraftStoreKitEvidence \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$output/test-derived" \
  -resultBundlePath "$output/Plus.xcresult" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 240 \
  "${testing_args[@]}" ARCHS="$(uname -m)" CURRENT_PROJECT_VERSION=16 CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$output/storekit-test.log" || status=$?
tail -n 85 "$output/storekit-test.log"
if [[ -d "$output/Plus.xcresult" ]]; then
  xcrun xcresulttool get log --path "$output/Plus.xcresult" --type console > "$output/console.log" 2> "$output/console-export.log" || true
  xcrun xcresulttool export attachments --path "$output/Plus.xcresult" --output-path "$output/attachments" || { if [[ "$status" = 0 ]]; then exit 25; fi; }
fi
exit "$status"
