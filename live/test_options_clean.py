# Test of options_clean.py (the 3D's index table cleaned after the game's Options screen was drawn over it), with no
# game: a fake memory built like the game's (the set-up code and the allocator's routine, byte for byte, English
# and French addresses; the allocator's record; the three tables) and a clock of the test's. Cleaned once when the
# Options screen closes in a mission; the mission left from the Options screen; opened before a mission, the first one
# or a later one; not another block outside a mission; not while
# the screen is open; not on one look; pointers out of range; the size bounded; the switch; the French game; a game
# with no such code; the bridge's call.   python live/test_options_clean.py
import os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('options_clean')
os.environ.pop('TN_OPTIONS_CLEAN', None)
import options_clean as oc
test_guard.seal()

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


BASE = 0x200000
EN = dict(setup=0x2ADF00, alloc=0x2C4F40, idx=0x438C34, pts=0x438C38, poly=0x438C30, arena=0x43E2A4, flag=0x35D018)
FR = dict(setup=0x2ADEF0, alloc=0x2C4FD0, idx=0x438CE4, pts=0x438CE8, poly=0x438CE0, arena=0x43E354, flag=0x35D038)
LO, SIZE = 0x46B024, 0x180000                        # the allocator's memory with Terra Nova Plus
IDX, PTS, POLY, FULL = 0x46C840, 0x47C840, 0x4A8640, 0x54AFB0     # as measured in a mission (14/12/2026)
OPT_TOP = 0x46BC40 + 0x4B000                         # the Options screen's 640 x 480 picture on the same memory


class Game:
    """a fake game's memory (a bytearray from 0), its writes kept"""

    def __init__(self, A=EN, sizes=(0x10000, 0x2BE00, 0x40000), ram=0x600000):
        self.A, self.m, self.writes, self.mission, self.said = A, bytearray(ram), [], True, []
        c, at = b'', A['setup']
        for k, (size, p) in enumerate(zip(sizes, (A['idx'], A['pts'], A['poly']))):
            c += b'\xb8' + struct.pack('<I', size) + b'\xe8' + struct.pack('<i', A['alloc'] - (at + 15 * k + 10)) + b'\xa3' + struct.pack('<I', p)
        self.m[at:at + len(c) + 1] = c + b'\xe9'
        f = bytes.fromhex('53515289c2803d') + struct.pack('<I', A['flag']) + bytes.fromhex('00740cb8') + struct.pack('<I', A['arena']) + b'\xe8'
        self.m[A['alloc']:A['alloc'] + len(f)] = f
        self.set(A['arena'], LO, SIZE, FULL)
        self.set(A['idx'], IDX); self.set(A['pts'], PTS); self.set(A['poly'], POLY)

    def set(self, a, *v): self.m[a:a + 4 * len(v)] = struct.pack('<%dI' % len(v), *v)
    def top(self, v): self.set(self.A['arena'] + 8, v)
    def read(self, a, n): return bytes(self.m[a:a + n])

    def write(self, a, d):
        self.writes.append((a, len(d))); self.m[a:a + len(d)] = d

    def dirty(self, a=IDX - 0x100, n=0x10000 + 0x200): self.m[a:a + n] = b'\xf9' * n
    def code(self): return bytes(self.m[BASE:BASE + 0x140000])

    def cleaner(self, **kw):
        return oc.OptionsClean(self.code(), BASE, self.read, self.write, lambda: self.mission, self.said.append, **kw)


def run(c, t, n=4):
    """n looks, 60 ms apart (one each: the cleaner looks every 50 ms); the clock after them"""
    for _ in range(n):
        t += 0.06; c.step(t)
    return t


try:
    # ---- the game's code found
    g = Game(); c = g.cleaner()
    check('English game: the set-up, the tables\' pointers and the allocator found from the code',
          c.adr == {k: EN[k] for k in ('setup', 'idx', 'pts', 'poly', 'arena')}, c.adr)
    check('... said at start', c.describe() == 'options clean: on (set-up 0x2adf00, index table at [0x438c34], allocator 0x43e2a4)', c.describe())
    f = Game(FR); cf = f.cleaner()
    check('French game: its own addresses, from its code', cf.adr == {k: FR[k] for k in ('setup', 'idx', 'pts', 'poly', 'arena')}, cf.adr)
    blank = oc.OptionsClean(bytes(0x140000), BASE, g.read, g.write, lambda: True, g.said.append)
    check('a game without that code: off, said so, no read', blank.adr is None and 'not found' in blank.describe() and blank.step(1.0) is False)
    half = Game(); half.m[EN['alloc'] + 3] = 0x90
    check('the allocator\'s routine not as known: off', half.cleaner().adr is None)

    # ---- a mission, nothing drawn over: never a write
    t = run(c, 100.0, 40)
    g.dirty()                                       # (even with a table full of anything: not ours to judge)
    t = run(c, t, 40)
    check('a mission with no Options screen: nothing written', g.writes == [] and g.said == [])
    g.m[IDX - 0x100:IDX + 0x10100] = bytes(0x10200)

    # ---- the Options screen opened in a mission, then closed
    g.top(0x46BC40); t = run(c, t, 1)               # (the 3D closed: its memory given back)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 30)    # the screen's picture, over the tables
    check('the Options screen open: nothing written', g.writes == [] and c.armed)
    g.top(0x46BC40); t = run(c, t, 1)               # closed: the picture given back ...
    g.top(FULL); t = run(c, t, 1)                   # ... and the 3D set up again, the same addresses
    check('closed: not on the first look', g.writes == [])
    t = run(c, t, 1)
    check('... cleaned at the second: one write of the table, exactly', g.writes == [(IDX, 0x10000)], g.writes)
    check('... zeros in it, the bytes around it untouched', g.read(IDX, 0x10000) == bytes(0x10000) and
          g.read(IDX - 0x100, 0x100) == b'\xf9' * 0x100 and g.read(IDX + 0x10000, 0x100) == b'\xf9' * 0x100)
    check('... one line', g.said == ['options screen left: 3D index table cleaned (16384 non-zero entries)'], g.said)
    g.dirty(IDX, 0x40); t = run(c, t, 60)
    check('once: the mission goes on, the 3D writes its table, nothing more written', len(g.writes) == 1 and len(g.said) == 1)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 5); g.top(FULL); t = run(c, t, 5)
    check('opened and closed again: cleaned again', g.writes == [(IDX, 0x10000)] * 2 and len(g.said) == 2 and c.cleans == 2)

    # ---- the mission left from the Options screen (Abort): the memory is free
    g = Game(); c = g.cleaner(); t = run(c, 200.0, 5)
    g.top(OPT_TOP); g.dirty(IDX, 0x1000); t = run(c, t, 5)
    g.mission = False; g.top(0x46BC40); t = run(c, t, 3)
    check('the mission left from the Options screen: cleaned while the memory is free',
          g.writes == [(IDX, 0x10000)] and g.said == ['options screen left: 3D index table cleaned (1024 non-zero entries)'], (g.writes, g.said))

    # ---- not outside a mission
    g = Game(); c = g.cleaner(); g.mission = False; t = run(c, 300.0, 5)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 20); g.top(0x46BC40); t = run(c, t, 20); g.top(FULL); t = run(c, t, 20)
    check('a screen on that memory outside a mission: nothing written', g.writes == [] and g.said == [] and not c.armed)

    # ---- the Options screen opened before a mission: the menus hold nothing there, its picture is at the very bottom
    def menus(A=EN, first=True):
        """the outfitting of a first mission (the tables' pointers still zero), or of a later one"""
        g = Game(A); g.mission = False; g.top(LO)
        if first: g.set(A['idx'], 0); g.set(A['pts'], 0); g.set(A['poly'], 0)
        return g, g.cleaner()

    def opened(g, c, t, n=20):
        g.top(LO + 0x4B000); g.dirty(LO, 0x4B000 + 0x100)       # (0x100 more: somebody else's, to see it untouched)
        return run(c, t, n)

    for name, A in (('English', EN), ('French', FR)):
        g, c = menus(A); t = opened(g, c, run(c, 350.0, 20))
        check('%s game, the options opened at the first outfitting: nothing written while they are open' % name, g.writes == [] and g.said == [])
        g.top(LO); t = run(c, t, 1)
        check('... closed: not on the first look', g.writes == [])
        t = run(c, t, 1)
        check('... at the second its whole picture is gone, in one write', g.writes == [(LO, 0x4B000)] and g.read(LO, 0x4B000) == bytes(0x4B000), g.writes)
        check('... what follows it untouched', g.read(LO + 0x4B000, 0x100) == b'\xf9' * 0x100)
        check('... one line', g.said == ['options screen left before a first mission: its picture cleaned off the 3D\'s memory (76800 non-zero entries)'], g.said)
        t = run(c, t, 40)
        check('... once', len(g.writes) == 1)
        t = opened(g, c, t); g.top(LO); t = run(c, t, 3)
        check('... opened again (the level looked at): cleaned again', g.writes == [(LO, 0x4B000)] * 2, g.writes)
        g.mission = True; g.set(A['idx'], IDX); g.set(A['pts'], PTS); g.set(A['poly'], POLY)
        for top in (0x46BC40, FULL, FULL, 0x46BC40, 0x46BC40, FULL): g.top(top); t = run(c, t, 1)
        check('... the mission begins on a clean table, nothing more written', g.read(IDX, 0x10000) == bytes(0x10000) and len(g.writes) == 2, g.writes)
    g, c = menus(first=False); t = opened(g, c, run(c, 360.0, 5)); g.top(LO); t = run(c, t, 5)
    check('at a later outfitting: the table alone, its place is known', g.writes == [(IDX, 0x10000)] and
          g.said == ['options screen left: 3D index table cleaned (16384 non-zero entries)'], (g.writes, g.said))
    g, c = menus(); t = opened(g, c, run(c, 370.0, 5))           # (a busy PC: no look between the options and the mission)
    g.mission = True; g.set(EN['idx'], IDX); g.set(EN['pts'], PTS); g.set(EN['poly'], POLY); g.top(FULL); t = run(c, t, 2)
    check('not seen closed before the mission: the table cleaned in its first pictures', g.writes == [(IDX, 0x10000)], g.writes)
    g, c = menus(); t = opened(g, c, run(c, 375.0, 5)); g.mission = True; g.top(LO + 0x60000); t = run(c, t, 20)
    check('... something else taking that memory before the tables have a place: never written over', g.writes == [] and c.armed)
    g, c = menus(); co = 0x46D024; g.set(EN['arena'], co, SIZE, co); t = run(c, 377.0, 5)       # (co-op: its code just below)
    g.m[0x46B024:co] = b'\xc3' * (co - 0x46B024); g.m[co:co + 0x4B100] = b'\xf9' * 0x4B100
    g.top(co + 0x4B000); t = run(c, t, 20); g.top(co); t = run(c, t, 5)
    check('Terra Nova Plus for co-op, its code under that memory: untouched, the picture above it gone', g.writes == [(co, 0x4B000)] and
          g.read(0x46B024, co - 0x46B024) == b'\xc3' * (co - 0x46B024), g.writes)
    for top in (0x100, 0x4AFFF, 0x4B001, 0x96000, SIZE):
        g, c = menus(); t = run(c, 380.0, 5); g.top(LO + top); g.dirty(LO, 0x4B000); t = run(c, t, 20); g.top(LO); t = run(c, t, 5)
        if g.writes or c.armed: break
    check('a block of any other size in the menus: not a screen, nothing written', g.writes == [] and not c.armed, hex(top))
    g, c = menus(first=False); t = opened(g, c, run(c, 390.0, 5)); g.top(FULL); t = run(c, t, 20)
    check('the options closed, something past the tables outside a mission: not the 3D\'s, wait', g.writes == [] and c.armed)
    g.top(LO); t = run(c, t, 2)
    check('... cleaned once it is free', g.writes == [(IDX, 0x10000)], g.writes)

    # ---- the game's own passing blocks (0x46C9C0 between two pictures, measured: 2 looks in 100)
    g = Game(); c = g.cleaner(); t = run(c, 400.0, 5)
    g.dirty(); g.top(IDX + 0x10000); t = run(c, t, 1); g.top(FULL); t = run(c, t, 20)
    check('the top in the range for one look: not taken for a screen', g.writes == [] and not c.armed)
    g.top(0x46C9C0); t = run(c, t, 3); g.top(FULL); t = run(c, t, 20)
    check('... for three looks in a row: not yet', g.writes == [] and not c.armed)
    for k in range(40):
        g.top((0x46C9C0, 0x46BC40, 0x46C9C0, FULL)[k % 4]); t = run(c, t, 1)
    check('... every other look for two seconds: not a screen', g.writes == [] and not c.armed)
    for k in range(40):
        g.top((0x46C9C0, 0x46D2E0)[k % 2]); t = run(c, t, 1)
    g.top(FULL); t = run(c, t, 20)
    check('... in the range but never the same top four times running: not a screen', g.writes == [] and not c.armed)
    g.top(0x46C9C0); t = run(c, t, 4); g.top(FULL); t = run(c, t, 2)
    check('the same top four looks in a row: a screen, cleaned after it', g.writes == [(IDX, 0x10000)], g.writes)

    # ---- the allocator moving as the screen closes
    g = Game(); c = g.cleaner(); t = run(c, 500.0, 5)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 5)
    for top in (0x46BC40, 0x46C440, 0x4E8640, 0x500000, FULL):
        g.top(top); t = run(c, t, 1)
    check('the top never twice the same: not yet', g.writes == [])
    t = run(c, t, 1)
    check('... then at rest: cleaned', g.writes == [(IDX, 0x10000)])

    # ---- the screen opened again just as its table is read
    g = Game(); took = []

    def meanwhile(a, n):
        d = g.read(a, n)
        if n == 0x10000 and not took: took.append(n); g.top(OPT_TOP)
        return d
    c = oc.OptionsClean(g.code(), BASE, meanwhile, g.write, lambda: g.mission, g.said.append); t = run(c, 550.0, 5)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 5); g.top(FULL); t = run(c, t, 2)
    check('opened again between the look and the write: nothing written over it', took == [0x10000] and g.writes == [] and c.armed, (took, g.writes))
    t = run(c, t, 20); g.top(FULL); t = run(c, t, 2)
    check('... cleaned once it is closed for good', g.writes == [(IDX, 0x10000)], g.writes)

    # ---- the table already clean
    g = Game(); c = g.cleaner(); t = run(c, 600.0, 5)
    g.top(OPT_TOP); t = run(c, t, 5); g.top(FULL); t = run(c, t, 5)
    check('nothing in the table: no write, no line', g.writes == [] and g.said == [] and not c.armed)

    # ---- pointers out of range
    def spoiled(what, **kw):
        g = Game(**kw.pop('game', {})); c = g.cleaner(); t = run(c, 700.0, 5)
        what(g)
        g.top(OPT_TOP); g.dirty(); t = run(c, t, 5); g.top(FULL); t = run(c, t, 5)
        return g

    for name, what in (('the table\'s pointer zero', lambda g: g.set(EN['idx'], 0)),
                       ('the table\'s pointer below the allocator\'s memory', lambda g: g.set(EN['idx'], LO - 4)),
                       ('the table\'s pointer in the game\'s data', lambda g: g.set(EN['idx'], 0x389F38)),
                       ('the table ending past the allocator\'s memory', lambda g: (g.set(EN['idx'], LO + SIZE - 0x8000), g.set(EN['pts'], 0))),
                       ('the allocator\'s record empty', lambda g: g.set(EN['arena'], 0, 0, 0)),
                       ('the allocator\'s top outside its memory', lambda g: g.set(EN['arena'], LO, 0x1000, FULL)),
                       ('a size not believed in the set-up code', lambda g: g.set(EN['setup'] + 1, 0x400000)),
                       ('the set-up code changed', lambda g: g.m.__setitem__(EN['setup'], 0x90))):
        g = spoiled(what)
        check(name + ': nothing written', g.writes == [] and g.said == [], g.writes)

    # ---- the size
    g = spoiled(lambda g: g.set(EN['pts'], IDX + 0x4000))
    check('the points table closer than the code\'s size: the write stops at it', g.writes == [(IDX, 0x4000)] and
          g.read(IDX + 0x4000, 0x100) == b'\xf9' * 0x100, g.writes)
    g = Game(sizes=(0x4000, 0x7242, 0x7D00)); c = g.cleaner(); g.set(EN['arena'], 0x465024, 0x4E000, 0x480000)
    i0 = 0x466840; g.set(EN['idx'], i0); g.set(EN['pts'], i0 + 0x4000); g.set(EN['poly'], i0 + 0x4000 + 0x7244)
    t = run(c, 800.0, 5); g.top(i0 + 0x100); g.dirty(i0 - 0x100, 0x4200); t = run(c, t, 5); g.top(0x480000); t = run(c, t, 5)
    check('the plain game (no TN+): its own size, 0x4000', g.writes == [(i0, 0x4000)], g.writes)
    g = Game(sizes=(0x4000, 0x7242, 0x7D00)); c = g.cleaner()        # (the bridge started before TN+ set its sizes)
    g.set(EN['setup'] + 1, 0x10000); g.set(EN['setup'] + 0x10, 0x2BE00); g.set(EN['setup'] + 0x1F, 0x40000)
    t = run(c, 900.0, 5); g.top(OPT_TOP); g.dirty(); t = run(c, t, 5); g.top(FULL); t = run(c, t, 5)
    check('the sizes changed after the start: read as the game has them', g.writes == [(IDX, 0x10000)], g.writes)

    # ---- the pace
    g = Game(); c = g.cleaner(); n = [0]
    rd = c.read
    c.read = lambda a, k: (n.__setitem__(0, n[0] + 1), rd(a, k))[1]
    for k in range(1000): c.step(1000.0 + k * 0.001)
    check('1000 calls in a second: 20 looks, 5 small reads each', n[0] in (100, 105), n[0])

    # ---- the switch
    g = Game(); c = g.cleaner(on=False); t = run(c, 1100.0, 5)
    g.top(OPT_TOP); g.dirty(); t = run(c, t, 5); g.top(FULL); t = run(c, t, 5)
    check('TN_OPTIONS_CLEAN=0: nothing read into, nothing written, said at start', g.writes == [] and c.adr is None and
          c.describe() == 'options clean: off (TN_OPTIONS_CLEAN=0)')
    import subprocess
    p = subprocess.run([sys.executable, '-c', 'import options_clean as o; print(o.ON)'], cwd=HERE, capture_output=True, text=True,
                       stdin=subprocess.DEVNULL, env=dict(os.environ, TN_OPTIONS_CLEAN='0'))
    q = subprocess.run([sys.executable, '-c', 'import options_clean as o; print(o.ON)'], cwd=HERE, capture_output=True, text=True,
                       stdin=subprocess.DEVNULL, env={k: v for k, v in os.environ.items() if k != 'TN_OPTIONS_CLEAN'})
    check('the switch read from the environment: 0 = off, on without it', p.stdout.strip() == 'False' and q.stdout.strip() == 'True', (p.stdout, q.stdout, p.stderr))

    # ---- the French game
    f = Game(FR); cf = f.cleaner(); t = run(cf, 1200.0, 5)
    f.top(OPT_TOP); f.dirty(); t = run(cf, t, 5); f.top(0x46BC40); t = run(cf, t, 1); f.top(FULL); t = run(cf, t, 3)
    check('French game: cleaned the same way through its own pointers', f.writes == [(IDX, 0x10000)] and
          f.said == ['options screen left: 3D index table cleaned (16384 non-zero entries)'] and f.read(IDX, 0x10000) == bytes(0x10000), f.writes)
    f = Game(FR); f.set(EN['idx'], 0x500000); f.set(EN['arena'], 1, 2, 3); cf = f.cleaner(); t = run(cf, 1300.0, 5)
    f.top(OPT_TOP); f.dirty(); t = run(cf, t, 5); f.top(FULL); t = run(cf, t, 5)
    check('... nothing read at the English addresses', f.writes == [(IDX, 0x10000)], f.writes)

    # ---- the bridge
    src = open(os.path.join(HERE, 'live_bridge.py'), encoding='utf-8').read()
    check('live_bridge.py: made from the game\'s code with its own read, write and "in a mission"',
          'options_clean.OptionsClean(code, 0x200000, g.read, g.write, en_mission_jeu,' in src)
    check('... stepped in its loop, a failure said and not fatal', 'opt_clean.step(time.time())' in src and "print('options clean: %r' % (ex,), flush=True); opt_clean = None" in src)
    check('... its code read from 0x200000', 'code = g.read(0x200000, 0x140000)' in src)
finally:
    pass
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)
