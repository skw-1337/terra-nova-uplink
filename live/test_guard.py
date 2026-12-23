# The tests' safety catch, Python side (twin of live/test_guard.gd; 13/12/2026: a test overwrote the owner's real
# walk_anim.json). Every Python test calls it first, before importing the live modules, then seals them:
#   import test_guard; test_guard.sandbox('my_test')     (APPDATA / LOCALAPPDATA: a folder of its own under TEMP)
#   import coop_guest ...
#   test_guard.seal()                                      (every known writer pointed into that folder, else REFUSED)
# The interpreter keeps the user site it started with, and PYTHONUSERBASE keeps it for child pythons. The folder is
# removed at exit. A game folder a test writes in: test_guard.fake_game() (a new one with the fixtures' marker) or
# test_guard.require_fake_game(path) (refuses any other).
#   python live/test_guard.py                       proves each refusal on real-looking paths
#   python live/test_guard.py fake-game SRC DST     a fake game for test_editor_session.gd: SRC's TNOVA/DATA and
#                                                   TNOVA/MAPS copied into DST (new, under TEMP), with the marker
import atexit, os, shutil, site, sys, tempfile, time

MARK = os.path.join('TNOVA', '.uplink-test-fake')
REAL = ('program files', 'steamapps', 'gog galaxy', '/gog games', 'app_userdata/terra nova uplink', 'uplinklauncher')
_box = None
_null = None


def _norm(p):
    return os.path.normcase(os.path.abspath(p)).replace('\\', '/').lower().rstrip('/')


def temp_roots(env=None):
    """TEMP / TMP / the temp folder, kept only when they look like one (not a drive's root, 'temp' or 'tmp' in it)"""
    out = []
    for t in (env if env is not None else [os.environ.get('TEMP', ''), os.environ.get('TMP', ''), tempfile.gettempdir()]):
        if not t:
            continue
        n = _norm(t)
        if len(n) > 3 and ('temp' in n or 'tmp' in n) and n not in out:
            out.append(n)
    return out


def is_private(p, roots=None):
    n = _norm(p)
    return any(n.startswith(r + '/') for r in (temp_roots() if roots is None else roots))


def real_looking(p):
    n = _norm(p)
    return any(w in n for w in REAL)


def refuse(why):
    print('REFUSED: ' + why)
    sys.stdout.flush()
    raise SystemExit(2)


def sandbox(name='test'):
    """The test's own folder under TEMP; APPDATA and LOCALAPPDATA moved into it (child processes too)"""
    global _box
    if _box:
        return _box
    os.environ.setdefault('PYTHONUSERBASE', site.getuserbase())       # (child pythons still find numpy & co)
    box = tempfile.mkdtemp(prefix='uplink_%s_' % name)
    if not is_private(box) or real_looking(box):
        shutil.rmtree(box, True)
        refuse('the temporary folder %s is not under TEMP: nothing done' % box)
    _box = box
    atexit.register(_remove, box)
    for k in ('APPDATA', 'LOCALAPPDATA'):
        os.makedirs(os.path.join(box, k), exist_ok=True)
        os.environ[k] = os.path.join(box, k)
    for k in ('TN_COOP_SHOTLOG', 'TN_JITTER_EYE', 'TN_JITTER_BRIDGE', 'TN_TAPE'):   # (test-only logs, never inherited)
        os.environ.pop(k, None)
    return box


def _remove(box):
    for _ in range(25):                                       # (a child just closed can hold a handle a moment)
        shutil.rmtree(box, True)
        if not os.path.exists(box):
            return
        time.sleep(0.2)
    print('test_guard: could not remove %s' % box)


def path(*parts):
    """a path in the test's own folder"""
    return os.path.join(sandbox(), *parts)


# module -> its attributes that name a file or folder it writes (module-level, set at import)
WRITERS = {'coop_lobby': ['UNDO'], 'coop_name': ['UNDO'], 'host_anim': ['CACHE'], 'walk_anim': ['CACHE'],
           'tnre': ['SNAPS', 'SHOTS'], 'coop_shot_log': ['PATH'], 'illegal_watch': ['LOGS'], 'game_window': ['FILE']}


def seal():
    """after the imports: every known writer pointed into the test's folder, coop_guest's log to nowhere; checked"""
    global _null
    box = sandbox()
    if 'coop_guest' in sys.modules and 'host_anim' not in sys.modules:
        import host_anim                                      # noqa: F401  (coop_guest imports it later, in a call)
    for mod, attrs in WRITERS.items():
        m = sys.modules.get(mod)
        for a in attrs if m else ():
            v = getattr(m, a, None)
            if v:
                setattr(m, a, os.path.join(box, mod + '_' + os.path.basename(v)))
    cg = sys.modules.get('coop_guest')
    if cg is not None:
        if _null is None:
            _null = open(os.devnull, 'w', encoding='utf-8')
        cg._LOG = _null                                       # (its print() wrote live/logs/coop_host_<date>.log)
    verify()
    return box


def verify():
    """REFUSED unless every known writer points into the test's folder (or nowhere)"""
    box = _norm(sandbox())
    bad = []
    for mod, attrs in WRITERS.items():
        m = sys.modules.get(mod)
        for a in attrs if m else ():
            v = getattr(m, a, None)
            if v and not _norm(v).startswith(box + '/'):
                bad.append('%s.%s = %s' % (mod, a, v))
    cg = sys.modules.get('coop_guest')
    if cg is not None:
        lg = getattr(cg, '_LOG', None)
        if lg is None or _norm(getattr(lg, 'name', '')) != _norm(os.devnull):
            bad.append('coop_guest._LOG = %r (its print() writes live/logs)' % (lg,))
    if bad:
        refuse('a module would write outside the test\'s folder: ' + '; '.join(bad))


def game_dir_error(game):
    if not game:
        return 'no game folder given: a fake one made by the fixtures is needed'
    if real_looking(game):
        return '%s looks like a real game folder: never written by a test' % game
    if not os.path.isfile(os.path.join(game, MARK)):
        return '%s has no %s: not a fake game made by the fixtures' % (game, MARK)
    return ''


def require_fake_game(game):
    why = game_dir_error(game)
    if why:
        refuse(why)
    return game


def make_fake_game(d, roots=None):
    """the fixtures' marker in a new (or empty) folder under TEMP: '' or why not"""
    if real_looking(d) or not is_private(d, roots):
        return '%s: a fake game is only made in a folder under TEMP' % d
    if os.path.isdir(d) and os.listdir(d):
        return '%s is not empty: a fake game is made in a new folder' % d
    os.makedirs(os.path.join(d, 'TNOVA'), exist_ok=True)
    with open(os.path.join(d, MARK), 'w') as f:
        f.write('a fake game made by a test fixture (live/test_guard.py): tests may write here\n')
    return ''


def fake_game(name='game'):
    """a new fake game (marked) in the test's own folder"""
    d = path(name)
    why = make_fake_game(d)
    if why:
        refuse(why)
    return d


def copy_fake_game(src, dst):
    """SRC's TNOVA/DATA and TNOVA/MAPS (read only) into DST, a new folder under TEMP, with the marker"""
    if _norm(dst).startswith(_norm(src) + '/') or _norm(dst) == _norm(src):
        return 'the fake game cannot be inside the game it copies'
    why = make_fake_game(dst)
    if why:
        return why
    for sub in ('DATA', 'MAPS'):
        s = os.path.join(src, 'TNOVA', sub)
        if os.path.isdir(s):
            shutil.copytree(s, os.path.join(dst, 'TNOVA', sub))
    if not os.path.isfile(os.path.join(dst, 'TNOVA', 'DATA', 'RESMISS.RES')):
        return '%s: no TNOVA/DATA/RESMISS.RES copied from %s' % (dst, src)
    return ''


# ---- run on its own: each refusal proved
def _proof():
    fails = []

    def check(what, ok):
        print(('ok   ' if ok else 'FAIL ') + what)
        if not ok:
            fails.append(what)

    def refused(fn, *a):
        try:
            fn(*a)
        except SystemExit as e:
            return e.code == 2
        return False

    tmp = ['c:/users/someone/appdata/local/temp']
    check('real APPDATA folder is not private', not is_private('C:/Users/someone/AppData/Roaming/Godot/app_userdata/Terra Nova Uplink', tmp))
    check('a folder under TEMP is private', is_private('C:/Users/someone/AppData/Local/Temp/x/y', tmp))
    check('TEMP at a drive\'s root or not a temporary folder: not kept', temp_roots(['C:\\', 'C:/Users/someone/AppData']) == [])
    for g in ['C:/Program Files (x86)/GOG Galaxy/Games/Terra Nova Strike Force Centauri',
              'C:/Program Files (x86)/Steam/steamapps/common/Terra Nova Strike Force Centauri',
              'D:/SteamLibrary/steamapps/common/Terra Nova Strike Force Centauri', '']:
        check('game folder %r refused' % g, game_dir_error(g) != '' and refused(require_fake_game, g))
    check('make_fake_game in a real-looking or non-temporary place: refused',
          make_fake_game('C:/Program Files (x86)/GOG Galaxy/Games/Terra Nova Strike Force Centauri') != ''
          and make_fake_game('C:/Users/someone/Games/TN') != '')
    real_appdata = os.environ.get('APPDATA', '')
    box = sandbox('guard_proof')
    check('sandbox: APPDATA and LOCALAPPDATA in its own folder under TEMP',
          is_private(box) and os.environ['APPDATA'].startswith(box) and os.environ['LOCALAPPDATA'].startswith(box)
          and os.environ['APPDATA'] != real_appdata)
    plain = path('plain')
    os.makedirs(os.path.join(plain, 'TNOVA', 'DATA'))
    check('a copy under TEMP without the marker: refused', refused(require_fake_game, plain))
    check('make_fake_game in a folder that is not empty: refused', make_fake_game(plain) != '')
    g = fake_game()
    check('a fake game made by the fixtures: allowed', require_fake_game(g) == g)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    logs = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'logs')
    before = set(os.listdir(logs)) if os.path.isdir(logs) else set()
    import coop_guest, coop_lobby, coop_name, walk_anim
    real_undo = coop_lobby.UNDO
    seal()
    import host_anim
    check('seal: the lobby\'s and the name tag\'s undo files, walk_anim.json, host_anim.json in the test\'s folder',
          all(_norm(p).startswith(_norm(box) + '/') for p in (coop_lobby.UNDO, coop_name.UNDO, walk_anim.CACHE, host_anim.CACHE)))
    coop_guest.print('test_guard: this line goes nowhere')
    after = set(os.listdir(logs)) if os.path.isdir(logs) else set()
    check('coop_guest\'s print(): no new file in live/logs', after == before)
    coop_lobby.UNDO = real_undo
    check('a writer pointed back at the install: REFUSED', refused(verify))
    coop_lobby.UNDO = path('undo.json')
    walk_anim.CACHE = os.path.join(real_appdata or 'C:/Users/someone/AppData/Roaming', 'Godot', 'app_userdata',
                                   'Terra Nova Uplink', 'walk_anim.json')
    check('walk_anim.json at the player\'s real place: REFUSED', refused(verify))
    walk_anim.CACHE = path('walk_anim.json')
    saved, coop_guest._LOG = coop_guest._LOG, None
    check('coop_guest\'s log not sealed: REFUSED', refused(verify))
    coop_guest._LOG = saved
    verify()
    print('%d failed' % len(fails) if fails else 'all passed')
    return 1 if fails else 0


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == 'fake-game':
        why = copy_fake_game(sys.argv[2], sys.argv[3])
        print(why or 'fake game made: %s (set TN_GAME_DIR to it)' % sys.argv[3])
        sys.exit(2 if why else 0)
    sys.exit(_proof())
