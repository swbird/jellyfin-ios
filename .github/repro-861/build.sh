#!/bin/bash
# Release build, no signing and no additional native code.
set -euo pipefail
build="$RUNNER_TEMP/Release861"
mkdir -p "$build" "$RUNNER_TEMP/arms"
export EXPO_NO_TELEMETRY=1 EXPO_OFFLINE=1
export NODE_BINARY="$(command -v node)"
build_target() {
    local log="$build/$2.log"
    echo "Building $2 with $DEVELOPER_DIR"
    xcodebuild -project "$1" -target "$2" -sdk iphonesimulator -configuration Release \
        -jobs 3 ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO SYMROOT="$build/Products" OBJROOT="$build/Objects" \
        SHARED_PRECOMPS_DIR="$build/PCH" MODULE_CACHE_DIR="$build/ModuleCache" build > "$log" 2>&1 || {
        grep -m 10 'error:' "$log" | cut -c 1-450 || true
        tail -30 "$log" | cut -c 1-450
        exit 1
    }
    tail -2 "$log"
}
app="$build/Products/Release-iphonesimulator/Jellyfin.app"
build_target ios/Pods/Pods.xcodeproj Pods-Jellyfin
build_target ios/Jellyfin.xcodeproj Jellyfin
cp -R "$app" "$RUNNER_TEMP/arms/Baseline.app"
# Only change this one WebView prop in the second build.
python3 - <<'PY'
from pathlib import Path
file = Path('components/NativeShellWebView.tsx')
s = file.read_text()
line = 'allowsInlineMediaPlayback={true}'
assert s.count(line) == 1
file.write_text(s.replace(line, 'autoManageStatusBarEnabled={false}\n\t\t\t' + line))
PY
git diff -- components/NativeShellWebView.tsx
build_target ios/Jellyfin.xcodeproj Jellyfin
cp -R "$app" "$RUNNER_TEMP/arms/Candidate.app"
cd "$RUNNER_TEMP/arms"
cmp Baseline.app/Jellyfin Candidate.app/Jellyfin
if cmp -s Baseline.app/main.jsbundle Candidate.app/main.jsbundle; then
    echo 'The candidate JS bundle was not rebuilt.'
    exit 1
fi
grep -q autoManageStatusBarEnabled Candidate.app/main.jsbundle
shasum -a 256 */Jellyfin */main.jsbundle
tar -czf "$RUNNER_TEMP/arms.tgz" Baseline.app Candidate.app
