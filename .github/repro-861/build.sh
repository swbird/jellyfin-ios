#!/bin/bash
# Release build with only the RCTView backport. No signing or instrumentation.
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
cp -R "$app" "$RUNNER_TEMP/arms/Patched.app"
cd "$RUNNER_TEMP/arms"
# Reuse the first run's original 1.8.0.5 and the exact same JS in both apps.
tar -xzf "$RUNNER_TEMP/original/arms.tgz" Baseline.app
echo 'e5de4bf30bbac3f59409f33766e029ce727081649356dbde6252843d07a562ef  Baseline.app/Jellyfin' | shasum -a 256 -c -
echo 'a9836841869c1c961a940e94eb0bbade89bfdff599264ed4aedabcab357da912  Baseline.app/main.jsbundle' | shasum -a 256 -c -
shasum -a 256 Patched.app/main.jsbundle
cp Baseline.app/main.jsbundle Patched.app/main.jsbundle
cmp Baseline.app/main.jsbundle Patched.app/main.jsbundle
if cmp -s Baseline.app/Jellyfin Patched.app/Jellyfin; then
    echo 'Expected a different native build.'
    exit 1
fi
shasum -a 256 */Jellyfin */main.jsbundle
tar -czf "$RUNNER_TEMP/arms.tgz" Baseline.app Patched.app
