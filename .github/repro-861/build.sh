#!/bin/bash
# Run on the fork's pinned master with npm ci and the two-file fix already applied.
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
source_file=node_modules/react-native/React/Views/RCTView.m
cp "$source_file" "$build/installed.m"
git apply --reverse patches/react-native-51988.patch
echo '4996f1d2f948a8e680677c0342c04aee53badd3010000c2992390af4bea5b22e  node_modules/react-native/React/Views/RCTView.m' | shasum -a 256 -c -
build_target ios/Pods/Pods.xcodeproj Pods-Jellyfin
build_target ios/Jellyfin.xcodeproj Jellyfin
cp -R "$app" "$RUNNER_TEMP/arms/Baseline.app"

# Rebuild with exactly the RCTView.m produced by postinstall during npm ci.
cp "$build/installed.m" "$source_file"
git apply --reverse --check patches/react-native-51988.patch
build_target ios/Pods/Pods.xcodeproj Pods-Jellyfin
build_target ios/Jellyfin.xcodeproj Jellyfin
cp -R "$app" "$RUNNER_TEMP/arms/Patched.app"
cd "$RUNNER_TEMP/arms"
shasum -a 256 */Jellyfin */main.jsbundle
cmp Baseline.app/main.jsbundle Patched.app/main.jsbundle
if cmp -s Baseline.app/Jellyfin Patched.app/Jellyfin; then
    echo 'Expected a different native build.'
    exit 1
fi
shasum -a 256 */Jellyfin */main.jsbundle > checksums.txt
tar -czf "$RUNNER_TEMP/arms.tgz" Baseline.app Patched.app checksums.txt
