"""The guest's prediction stays out of the way when it is off (scripts/coop_predict.gd, TN_COOP_PREDICT).

Reads the files only (no game, no network): viewer.gd touches it at four places only, each behind the object that is
made only when TN_COOP_PREDICT is "1" / "true" / "on" or "views"; coop_feel.gd's one change is behind predict_walk, which only
coop_predict.gd sets; the coop protocol's version is unchanged; the prediction sends nothing but the empty numbered
move coop_feel.gd already sends; the bridge and the host's side do not know of it.
  python live/test_coop_predict_hooks.py
"""
import os
import re
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_predict_hooks')
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails = 0
checks = 0


def check(ok, what):
    global fails, checks
    checks += 1
    if not ok:
        fails += 1
    print(('ok   ' if ok else 'FAIL ') + what)


def read(rel):
    with open(os.path.join(ROOT, rel), encoding='utf-8') as f:
        return f.read().replace('\r\n', '\n')


viewer = read('scripts/viewer.gd').split('\n')
uses = [(i, l) for i, l in enumerate(viewer) if 'coop_predict' in l and not l.lstrip().startswith('#')]
code_uses = [(i, l.split('#')[0].strip()) for i, l in uses]
expected = [
    'if guest_win and _coop_predict() != null:',
    'coop_predict.view_in(pk)',
    'if coop_predict != null:',
    'var po: Vector3 = coop_predict.body_off()',
    'if coop_predict != null:',
    'coop_predict.apply()',
    'var coop_predict: RefCounted',
    'var coop_predict_env := OS.get_environment("TN_COOP_PREDICT").strip_edges().to_lower()',
    'func _coop_predict() -> RefCounted:',
    'if coop_predict == null and guest_win and coop_predict_env in ["1", "true", "on", "views"]:',
    'coop_predict = load("res://scripts/coop_predict.gd").new()',
    'coop_predict.v = self',
    'return coop_predict',
]
check([u for _, u in code_uses] == expected,
      'viewer.gd: coop_predict used at the four places only, in that order (%d lines)' % len(code_uses))
# each use outside its own factory is guarded on the line before (or is the guard)
for i, u in code_uses:
    if u.startswith(('if ', 'var coop_predict', 'func _coop_predict', 'coop_predict = load', 'return coop_predict')):
        continue
    if u == 'coop_predict.v = self':
        continue
    prev = viewer[i - 1].split('#')[0].strip()
    check(prev.startswith('if ') and 'coop_predict' in prev, 'viewer.gd line %d guarded: %s' % (i + 1, u))
# the factory: nothing made unless the switch says 1 / views, and only in the guest's window
fac = '\n'.join(viewer)
m = re.search(r'func _coop_predict\(\) -> RefCounted:\n(.*?)\n\n', fac, re.S)
check(m is not None and 'guest_win' in m.group(1) and 'coop_predict_env in ["1", "true", "on", "views"]' in m.group(1),
      'viewer.gd: _coop_predict makes nothing unless TN_COOP_PREDICT is 1 / true / on / views, in the guest window')
check('preload("res://scripts/coop_predict' not in fac, 'viewer.gd: the prediction is never preloaded (not loaded at all when off)')

feel = read('scripts/coop_feel.gd')
check(feel.count('predict_walk') == 3 and 'var predict_walk := false' in feel,
      'coop_feel.gd: predict_walk declared off and read once in amax')
pred = read('scripts/coop_predict.gd')
check('predict_walk = core.active' in pred, 'coop_predict.gd: the only one that sets predict_walk')
others = []
for d in ('scripts', 'live', 'launcher', 'tools'):
    for dp, _, fs in os.walk(os.path.join(ROOT, d)):
        for f in fs:
            if f.endswith(('.gd', '.py', '.cs')) and f not in ('viewer.gd', 'coop_feel.gd', 'coop_predict.gd',
                                                                'coop_predict_core.gd', 'test_coop_predict.gd',
                                                                'test_coop_predict_hooks.py'):
                with open(os.path.join(dp, f), encoding='utf-8', errors='replace') as fh:
                    t = fh.read()
                if 'predict_walk' in t or 'coop_predict' in t or 'TN_COOP_PREDICT' in t:
                    others.append(f)
check(not others, 'nothing else knows of it (bridge, host, TN+ side, launcher): %s' % (others or 'none'))

# OFF byte for byte: against the files as they were before the hooks (BASE, the commit that only added the core), the
# prediction's own lines of viewer.gd and coop_feel.gd are the guarded hooks above, each added exactly as many times as
# listed (coop_feel.gd: its one 'if' turned into the 'elif' after the new branch), and no other line of either file
# speaks of the prediction. Only those lines are compared, not the whole file: later fixes change both files elsewhere
# (13/12/2026, v5.5: the whole-file diff failed on them)
BASE = 'b2e762c'
import collections, subprocess
HOOK_LINES = {
    'scripts/viewer.gd': [l for l in expected] + ['p += Vector2(po.x, po.z)', 'ez += po.y'],
    'scripts/coop_feel.gd': ['var predict_walk := false', 'if predict_walk and walking():', 'l = 0.0',
                             'elif walk_lead_on and walking():'],
}
HOOK_GONE = {'scripts/coop_feel.gd': ['if walk_lead_on and walking():']}
PREDICT_WORDS = re.compile(r'coop_predict|predict_walk|TN_COOP_PREDICT|\bpo\.[xyz]\b')   # (not coop_feel's own predicted())


def code(lines):
    return [l.split('#')[0].strip() for l in lines]


for rel, allowed in HOOK_LINES.items():
    try:
        old = subprocess.run(['git', 'show', '%s:%s' % (BASE, rel)], cwd=ROOT, capture_output=True, check=True)
        old = code(old.stdout.decode('utf-8').replace('\r\n', '\n').split('\n'))
    except Exception as e:
        check(False, '%s: compared with %s (git: %s)' % (rel, BASE, e))
        continue
    new = code(read(rel).split('\n'))
    co, cn = collections.Counter(old), collections.Counter(new)
    want = collections.Counter(allowed)
    want.subtract(collections.Counter(HOOK_GONE.get(rel, [])))
    bad = ['%s (%+d, want %+d)' % (c, cn[c] - co[c], n) for c, n in want.items() if cn[c] - co[c] != n]
    odd = sorted(set(c for c in new if c and PREDICT_WORDS.search(c) and c not in want))
    check(not bad and not odd, '%s against %s: the prediction hook lines only, as listed (count off %s, other %s)'
          % (rel, BASE, bad or 'none', odd or 'none'))

net = read('scripts/coop_net.gd')
m = re.search(r'const COOP_VERSION := "(\d+)"', net)
check(m is not None and m.group(1) == '4', 'coop_net.gd: COOP_VERSION still "4"')

core = read('scripts/coop_predict_core.gd')
check('_play_send' not in core and 'put_packet' not in core and 'FileAccess' not in core,
      'coop_predict_core.gd: no network, no file')
sends = re.findall(r'_play_send\((.*)\)', pred)
check(len(sends) == 1 and 'look_sent(PackedByteArray([0x4D, 0, 0, 0, 0]), 0, 0)' in sends[0],
      'coop_predict.gd: sends only the empty numbered move coop_feel.gd already sends (%d)' % len(sends))
check('put_packet' not in pred, 'coop_predict.gd: no packet of its own')

print('%d / %d checks passed' % (checks - fails, checks))
sys.exit(1 if fails else 0)
