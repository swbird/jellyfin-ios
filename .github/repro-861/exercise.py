"""Real software-keyboard taps in an isolated iPhone 16 Pro or 17 simulator."""
import json
import pathlib
import subprocess
import sys
import time
import urllib.request

udid, keyboard, directory = sys.argv[1:]
out = pathlib.Path(directory)
out.mkdir(parents=True, exist_ok=True)
notes = (out / 'observations.jsonl').open('w')
base = 'http://127.0.0.1:18612'
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def run(*args, timeout=15):
    return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                          check=True).stdout


def tap(x, y):
    run('axe', 'tap', '--udid', udid, '-x', str(x), '-y', str(y))


def report():
    with opener.open(base + '/__861', timeout=3) as response:
        data = json.load(response)
    data['age_ms'] = int(1000 * time.time()) - data.pop('ts', 0)
    return data


def wait_for(field, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        state = report()
        if state['age_ms'] < 1200 and field in state.get('fields', {}):
            return True
        time.sleep(.35)
    return False


def capture(name, delay=.72):
    time.sleep(delay)
    run('xcrun', 'simctl', 'io', udid, 'screenshot', '--type=png', str(out / (name + '.png')))
    state = report()
    print(name, state, flush=True)
    print(json.dumps({'step':name, **state}), file=notes, flush=True)
    return state


def field(key):
    x, y = report()['fields'][key]
    tap(x, y + 62)  # native safe-area spacer, not part of WebView coordinates


def trace():
    # Only the simulator app's main-thread call tree. No memory or process dump.
    try:
        lines = run('xcrun','simctl','spawn',udid,'launchctl','list').splitlines()
        pid = next(s.split()[0] for s in lines if 'UIKitApplication:org.jellyfin.expo' in s)
        if not pid.isdigit():
            return
        tree = run('/usr/bin/sample',pid,'2','10').split('Call graph:')[-1]
        tree = tree.split('Total number in stack')[0].split('Binary Images:')[0]
        (out / 'stack.txt').write_text('\n'.join(tree.splitlines()[:90]))
    except Exception as err:
        print('No stack available:', type(err).__name__)


def enter(key):
    # n, i. Commit the first suggestion with the Chinese keyboard.
    tap(278, 720)
    tap(299, 611)
    if keyboard == 'zh':
        time.sleep(.45)
        tap(23, 563)
    return capture(key + '-input')


def check():
    if not wait_for('user', 45):
        capture('no-login-page')
        raise RuntimeError('Did not reach the login form')
    before = capture('01-login')
    field('user')
    capture('02-first-tap', 2.5)
    selected = run('xcrun', 'simctl', 'spawn', udid, 'defaults', 'read',
                   'com.apple.keyboard.preferences', 'KeyboardsCurrentAndNext')
    print('Keyboard preference after tap', selected, flush=True)
    (out / 'keyboard.txt').write_text(selected)
    after = enter('03-user')
    if after['edits'] == before['edits']:
        # A first-run keyboard tutorial can cover the keyboard. Preserve the original
        # screenshot and only try its Continue button if there was no input.
        trace()
        tap(201, 830)
        time.sleep(.8)
        field('user')
        capture('03b-refocus', 1)
        after = enter('03c-user')
    field('password')
    pw = capture('04-password', 1.2)
    if pw['focus'] != 'password' or pw['age_ms'] > 3000:
        trace()
        time.sleep(4)
        capture('04b-retry')
        raise RuntimeError('Password focus not confirmed; inspect screenshots and stack')
    tap(180, 611)
    tap(105, 611)
    typed = capture('05-password-entry')
    field('submit')
    submitted = capture('06-submitted', 4)
    if 'submit' in submitted.get('fields',{}) and submitted.get('focus') == '':
        # The first tap may only have dismissed the keyboard as the form scrolled.
        field('submit')
        capture('06b-submitted', 4)
    if wait_for('user', 1):
        raise RuntimeError('Simulated sign-in did not advance')
    # Tap search in the actual Jellyfin Web header. Also test re-focusing the
    # search field once the keyboard has been dismissed.
    tap(325, 86)
    if not wait_for('search', 12):
        capture('no-search')
        raise RuntimeError('Did not reach search')
    search = capture('07-search', 1.5)
    tap(359, 503)
    capture('08-dismiss', .9)
    field('search')
    capture('09-refocus', 1.4)
    result = enter('10-search')
    if result['edits'] <= search['edits'] or result['age_ms'] > 3000:
        raise RuntimeError('No search input confirmed')
    tap(80, 86)
    last = capture('11-back', 1.5)
    if 'search' in last.get('fields', {}) or last['age_ms'] > 3000:
        raise RuntimeError('Navigation after search not confirmed')
    if after['edits'] <= before['edits'] or typed['edits'] <= pw['edits'] or typed['focus'] != 'password':
        raise RuntimeError('Login input not confirmed')
    if keyboard == 'zh' and (not after['han'] or result['han'] <= search['han']):
        raise RuntimeError('Chinese characters not confirmed in both fields; inspect images')
    if keyboard == 'en' and ('en_US' not in selected or result['han'] or result['compositions']):
        raise RuntimeError('English control not confirmed')
    print('Completed simulated login, search entry and navigation. Check keyboard screenshots.')


try:
    check()
except Exception:
    trace()
    raise
