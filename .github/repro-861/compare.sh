#!/bin/bash
# One fresh device per runner, with only a simulated local server.
set -euo pipefail
test "$GITHUB_ACTIONS" = true
test "$GITHUB_REPOSITORY" = swbird/jellyfin-ios
tools=.github/repro-861
if [[ "$1" = prepare ]]; then
    runtime="com.apple.CoreSimulator.SimRuntime.iOS-${IOS/./-}"
    xcrun simctl list runtimes | grep -F "$runtime"
    if ! id=$(xcrun simctl create "JF-$CASE" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro "$runtime"); then
        echo "Falling back to iPhone 17" | tee evidence/model.txt
        id=$(xcrun simctl create "JF-$CASE" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$runtime")
    else
        echo "iPhone 16 Pro" | tee evidence/model.txt
    fi
    echo "$id" > "$RUNNER_TEMP/udid"
    bash "$tools/prepare.sh" "$id" "${CASE#*-}" "$RUNNER_TEMP/${CASE%-*}.app"
    exit
fi
id=$(cat "$RUNNER_TEMP/udid")
node "$tools/server.cjs" "$RUNNER_TEMP/usr/share/jellyfin/web" &
web_pid=$!
trap 'kill "$web_pid" 2>/dev/null || true' EXIT
curl --fail --silent --retry 5 --retry-connrefused http://127.0.0.1:18612/system/info/public
echo
uptime
xcrun simctl launch "$id" org.jellyfin.expo | tee "$RUNNER_TEMP/launch-861.txt"
pid=$(awk '/^org.jellyfin.expo:/ {print $2}' "$RUNNER_TEMP/launch-861.txt")
if python3 "$tools/exercise.py" "$id" "${CASE#*-}" evidence "$pid" 2>&1 | tee evidence/exercise.log; then
    echo "$IOS $CASE completed" >> "$GITHUB_STEP_SUMMARY"
else
    echo "$IOS $CASE needs inspection" >> "$GITHUB_STEP_SUMMARY"
    xcrun simctl io "$id" screenshot evidence/end.png || true
    exit 1
fi
