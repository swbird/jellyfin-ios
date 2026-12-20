"""Real software-keyboard taps in an isolated iPhone 16 Pro or 17 simulator."""
import json
import os
import pathlib
import select
import subprocess
import sys
import time
import urllib.request

udid, keyboard, directory, pid = sys.argv[1:]
scenario = os.environ.get('SCENARIO', 'manual')
picker = scenario.startswith('picker-')
quick = scenario in ('quick', 'picker-quick')
out = pathlib.Path(directory)
out.mkdir(parents=True, exist_ok=True)
notes = (out / 'observations.jsonl').open('w')
base = 'http://127.0.0.1:18612'
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def run(*args, timeout=100):
    return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                          check=True).stdout


driver = subprocess.Popen(['axe', 'serve', '--udid', udid],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def command(line=None):
    initial = report() if line else None
    for attempt in range(3):
        if line:
            print(line, file=driver.stdin, flush=True)
        if not select.select([driver.stdout], [], [], 120)[0]:
            raise TimeoutError('No response from the input driver')
        response = json.loads(driver.stdout.readline())
        if not response['didError']:
            return response['data']['result']
        reason = response.get('error', {}).get('code')
        if line and reason == 'inputFailed':
            # An overloaded runner can miss the tap acknowledgement. Never
            # re-send an ambiguous tap. Require evidence from the test page.
            time.sleep(2)
            actual = report()
            if actual['age_ms'] < 2000 and (actual['taps'] > initial['taps'] or actual['edits'] > initial['edits']):
                print('Tap acknowledged by web page despite driver timeout', flush=True)
                return {'outcome': 'completed'}
        if not line or reason != 'rejectedBeforeInput' or attempt == 2:
            raise RuntimeError(response)
        print('Driver rejected this tap before delivery. Retrying.', flush=True)
        time.sleep(4)


def tap(x, y):
    print('Tap', x, y, time.time(), flush=True)
    if command(f'tap --tap-style simulator -x {x} -y {y}')['outcome'] != 'completed':
        raise RuntimeError('Tap was not delivered')
    time.sleep(.35)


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


def trace(name):
    # Sample only the test app's main-thread call tree, never process memory.
    try:
        if not pid.isdigit():
            return
        app_path = run('ps', '-ww', '-p', pid, '-o', 'comm=').strip()
        if not app_path.endswith(('/Baseline.app/Jellyfin', '/Patched.app/Jellyfin', '/Jellyfin.app/Jellyfin')):
            # Require a matching PID from this specific simulator if ps abbreviates its output.
            jobs = run('xcrun', 'simctl', 'spawn', udid, 'launchctl', 'list')
            if not any('UIKitApplication:org.jellyfin.expo[' in row and row.split()[0] == pid
                       for row in jobs.splitlines()):
                print('Could not verify simulator process identity', flush=True)
                return
        tree = run('/usr/bin/sample',pid,'2','10').split('Call graph:')[-1]
        tree = tree.split('Total number in stack')[0].split('Binary Images:')[0]
        lines = tree.splitlines()[:280]
        end = next((i for i,t in enumerate(lines) if 'Thread_' in t and i > 2 and 'DispatchQueue_1:' not in t), len(lines))
        tree = '\n'.join(lines[:end])
        if 'com.apple.main-thread' not in tree:
            print('No main thread call graph', flush=True)
            return
        (out / (name + '-stack.txt')).write_text(tree)
        print(name, 'stack includes recursive labels:', 'RCTRecursiveAccessibilityLabel' in tree, flush=True)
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
    if not command()['ready']:
        raise RuntimeError('Input driver not ready')
    if not wait_for('profile' if picker else 'user', 160):
        capture('no-login-page')
        raise RuntimeError('Did not reach the login form')
    before = capture('01-login')
    if not picker:
        trace('01-before-input')
    if picker:
        if 'user' in before['fields'] or 'profile' not in before['fields']:
            raise RuntimeError('Expected the user picker with no login field')
        trace('01-before-input')
        if not quick:
            field('manual')
            if not wait_for('user', 40):
                capture('01-no-form')
                raise RuntimeError('Could not switch from the picker to manual login')
            before = capture('01-manual')
            trace('01-manual-before-tap')
    if scenario == 'password':
        field('password')
        first = capture('02-first-password-tap', 2.5)
        if first['taps'] <= before['taps']:
            raise RuntimeError('No touch reached the login page')
        trace('02-password')
        tap(180, 611)
        tap(105, 611)
        typed = capture('03-password-input', 2)
        field('user')
        switched = capture('04-username', 3)
        if typed['focus'] != 'password' or typed['edits'] <= before['edits']:
            raise RuntimeError('No entry with password focused first')
        if switched['focus'] != 'user' or switched['age_ms'] > 3000:
            raise RuntimeError('Failed to switch to username after entering password')
        print('Completed password-first typing and switch to username.')
        return
    if quick:
        if not wait_for('quick', 20):
            raise RuntimeError('Quick Connect button did not appear')
        field('quick')
        capture('02-quick-connect', 1)
        for _ in range(45):
            if ('profile' if picker else 'user') not in report()['fields']:
                break
            time.sleep(1)
        logged_in = capture('06-quick-result', 3)
        if 'profile' in logged_in['fields'] or 'user' in logged_in['fields']:
            raise RuntimeError('Quick Connect did not advance')
        trace('06-before-search')
    else:
        login(before)
    if wait_for('user', 1):
        raise RuntimeError('Simulated sign-in did not advance')
    search_page()


def login(before):
    field('user')
    tapped = capture('02-first-tap', 2.5)
    if tapped['taps'] <= before['taps']:
        time.sleep(3)
        tapped = report()
        if tapped['taps'] <= before['taps']:
            field('user')
            tapped = capture('02b-retry-tap', 2.5)
        if tapped['taps'] <= before['taps']:
            raise RuntimeError('No touch reached the login page')
    trace('02-focus')
    try:
        selected = run('xcrun', 'simctl', 'spawn', udid, 'defaults', 'read',
                       'com.apple.keyboard.preferences', 'KeyboardsCurrentAndNext', timeout=25)
    except subprocess.SubprocessError:
        selected = 'Unavailable; review keyboard screenshots'
    print('Keyboard preference after tap', selected, flush=True)
    (out / 'keyboard.txt').write_text(selected)
    after = enter('03-user')
    if after['edits'] == before['edits']:
        # A first-run keyboard tutorial can cover the keyboard. Preserve the original
        # screenshot and only try its Continue button if there was no input.
        trace('03-no-input')
        tap(201, 830)
        time.sleep(.8)
        field('user')
        capture('03b-refocus', 1)
        after = enter('03c-user')
    field('password')
    pw = capture('04-password', 1.2)
    if pw['focus'] != 'password' or pw['age_ms'] > 3000:
        trace('04-no-focus')
        time.sleep(6)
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
    if after['edits'] <= before['edits'] or typed['edits'] <= pw['edits'] or typed['focus'] != 'password':
        raise RuntimeError('Login input not confirmed')
    if keyboard == 'zh' and not after['han']:
        raise RuntimeError('Chinese login input not confirmed')


def search_page():
    # Tap search in the actual Jellyfin Web header. Also test re-focusing the
    # search field once the keyboard has been dismissed.
    tap(325, 86)
    if not wait_for('search', 50):
        capture('no-search')
        raise RuntimeError('Did not reach search')
    search = capture('07-search', 1.5)
    if quick:
        trace('07-search')
    tap(359, 503)
    capture('08-dismiss', .9)
    field('search')
    capture('09-refocus', 1.4)
    if picker and quick:
        trace('09-refocus')
    result = enter('10-search')
    if result['edits'] <= search['edits'] or result['age_ms'] > 3000:
        trace('10-no-input')
        tap(80, 86)
        capture('11-back-after-no-input', 4)
        raise RuntimeError('No search input confirmed')
    tap(80, 86)
    last = capture('11-back', 1.5)
    if 'search' in last.get('fields', {}) or last['age_ms'] > 3000:
        raise RuntimeError('Navigation after search not confirmed')
    if keyboard == 'zh' and result['han'] <= search['han']:
        raise RuntimeError('Chinese search input not confirmed; inspect images')
    if keyboard == 'en' and (result['han'] or result['compositions']):
        raise RuntimeError('English control not confirmed')
    print('Completed simulated login, search entry and navigation. Check keyboard screenshots.')


try:
    check()
except Exception:
    trace('last')
    raise
finally:
    try:
        driver.stdin.close()
    except BrokenPipeError:
        pass
    try:
        driver.wait(timeout=10)
    except subprocess.TimeoutExpired:
        driver.terminate()
