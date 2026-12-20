#!/bin/bash
# Only run with a freshly created test simulator.
set -euo pipefail
id=$1
mode=$2
app=$3
en='en_US@sw=QWERTY;hw=Automatic'
zh='zh_Hans-Pinyin@sw=Pinyin-Simplified;hw=Automatic'
case "$mode" in
    en) first=$en; second=$zh;;
    zh) first=$zh; second=$en;;
    *) exit 2;;
esac
boot() {
    xcrun simctl bootstatus "$id" -b > /dev/null
}
pref() {
    xcrun simctl spawn "$id" defaults write "$@"
}
boot
# Keep the same language and locale for both keyboards.
pref -g AppleLanguages -array zh-Hans-CN en-US
pref -g AppleLocale -string zh_CN
pref -g AppleKeyboards -array "$first" "$second" emoji
pref -g ApplePasscodeKeyboards -array "$first" "$second" emoji
pref com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
pref com.apple.keyboard.preferences HardwareKeyboardLastSeen -bool false
pref com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool false
pref com.apple.keyboard.preferences KeyboardLastUsed -string "$first"
pref com.apple.keyboard.preferences KeyboardsCurrentAndNext -array "$first" "$first" "$second"
xcrun simctl shutdown "$id"
boot
xcrun simctl install "$id" "$app"
data=$(xcrun simctl get_app_container "$id" org.jellyfin.expo data)
# The ordinary Add Server screen saves the server URL in the same format.
# Do not use any hardware key events, which hide the software keyboard.
node - "$data" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const dir = path.join(process.argv[2], 'Library/Application Support/org.jellyfin.expo/RCTAsyncLocalStorage_V1');
fs.mkdirSync(dir, {recursive:true});
const server = {id:'local-fixture',url:'http://127.0.0.1:18612/'};
const ServerStore = JSON.stringify({state:{servers:[server]},version:0});
fs.writeFileSync(path.join(dir,'manifest.json'),JSON.stringify({ServerStore}),{flag:'wx'});
NODE
xcrun simctl spawn "$id" defaults read com.apple.keyboard.preferences KeyboardsCurrentAndNext
xcrun simctl launch "$id" org.jellyfin.expo
