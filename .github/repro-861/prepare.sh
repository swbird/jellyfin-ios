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
# Before the first boot, only in the freshly created test device.
python3 - "$id" "$first" "$second" <<'PY'
import pathlib, plistlib, sys, uuid
udid, first, second = sys.argv[1:]
device = pathlib.Path.home()/'Library/Developer/CoreSimulator/Devices'/str(uuid.UUID(udid)).upper()
device_name = plistlib.loads((device/'device.plist').read_bytes())['name']
assert device_name in ['JF-Baseline-zh','JF-Baseline-en','JF-Patched-zh','JF-Patched-en']
prefs = device/'data/Library/Preferences'
def update(name, **kw):
    path = prefs/(name+'.plist')
    obj = plistlib.loads(path.read_bytes()) if path.exists() else {}
    obj.update(kw)
    path.write_bytes(plistlib.dumps(obj, fmt=plistlib.FMT_BINARY))
boards = [first,second,'emoji']
update('.GlobalPreferences', AppleLanguages=['zh-Hans-CN','en-US'], AppleLocale='zh_CN',
       AppleKeyboards=boards, ApplePasscodeKeyboards=boards)
update('com.apple.keyboard.preferences', DidShowContinuousPathIntroduction=True,
       HardwareKeyboardLastSeen=False, AutomaticMinimizationEnabled=False,
       KeyboardLastUsed=first, KeyboardsCurrentAndNext=[first,first,second])
PY
xcrun simctl bootstatus "$id" -b | tail -8
uptime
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
xcrun simctl spawn "$id" defaults read com.apple.keyboard.preferences KeyboardsCurrentAndNext || true
