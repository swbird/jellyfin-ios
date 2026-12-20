#!/bin/bash
# Runs on disposable macOS runners. No physical devices, signing or Jellyfin account.
set -euo pipefail
test "$GITHUB_ACTIONS" = true
test "$GITHUB_REPOSITORY" = swbird/jellyfin-ios
tools=.github/repro-861
runtime="com.apple.CoreSimulator.SimRuntime.iOS-${IOS/./-}"
xcrun simctl list runtimes | grep -F "$runtime"
node "$tools/server.cjs" "$RUNNER_TEMP/usr/share/jellyfin/web" &
web_pid=$!
trap 'kill "$web_pid" 2>/dev/null || true' EXIT
sleep 1
curl --fail --silent http://127.0.0.1:18612/system/info/public
echo
failed=0
for test_case in Baseline-zh Baseline-en Candidate-zh Candidate-en; do
    app="${test_case%-*}"
    mode="${test_case#*-}"
    echo "::group::$test_case"
    echo "iOS $IOS / $app / $mode"
    evidence="evidence/$test_case"
    mkdir -p "$evidence"
    if ! id=$(xcrun simctl create "JF-$test_case" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro "$runtime"); then
        id=$(xcrun simctl create "JF-$test_case" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$runtime")
    fi
    # Both phone models have a 402 x 874 point portrait viewport.
    if bash "$tools/prepare.sh" "$id" "$mode" "$RUNNER_TEMP/$app.app" &&
       python3 "$tools/exercise.py" "$id" "$mode" "$evidence"; then
        echo "$IOS $test_case: completed" >> "$GITHUB_STEP_SUMMARY"
    else
        echo "$IOS $test_case: needs inspection" >> "$GITHUB_STEP_SUMMARY"
        xcrun simctl io "$id" screenshot "$evidence/end.png" || true
        failed=1
    fi
    xcrun simctl shutdown "$id" || true
    xcrun simctl delete "$id"
    echo "::endgroup::"
done
exit "$failed"
