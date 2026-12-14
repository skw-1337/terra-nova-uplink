# Offline check of the laptop review of 14/12/2026 (coop_world_sound.py tick / own_shots, coop_guest.py world_fault,
# coop_own_sound.py shot_log; no game, no port): a fault in a step of WorldSounds.tick after own_shots no longer leaves
# proj an update old (his shots still flying sounded again at every update: a buzz on his shot voice); own_shots
# remembers the slots it has sounded (own_done) so the same projectile read as new again is not sounded twice, while a
# new one in the slot still is; coop_guest.py logs every fault (one line every 5 s at most, with how many since, the
# first with its traceback); TN_COOP_SHOT_VOICE_LOG=1 logs his shot voice's path, off by default.
# python live/test_coop_shot_fault.py   (numpy for coop_guest: not with python -I)
import contextlib, io, os, struct, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_shot_fault')
import coop_world_sound as ws
import coop_own_sound as osd
import coop_guest as cg              # (numpy: the user site, not with python -I)
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Mem:
    def __init__(self):
        self.m = {}

    def read(self, a, n):
        return bytes(self.m.get(a + k, 0) for k in range(n))

    def write(self, a, b):
        for k, v in enumerate(b):
            self.m[a + k] = v


class Clock:
    t = 1000.0

    def time(self):
        return self.t

    def __getattr__(self, name):                         # (the rest: the real module's, coop_guest's print stamps)
        return getattr(time, name)


clock = Clock()
real_time, real_otime, real_gtime = ws.time, osd.time, cg.time
ws.time = osd.time = cg.time = clock

MASTER, NENT, HOST, GUEST, ENEMY, BRAIN = 0x200000, 24, 1, 2, 4, 5
g = Mem()
g.write(ws.W_SOUNDS + ws.W_REC * 7 + 2, struct.pack('<H', 2049))    # the machine gun's shot sound
g.write(ws.BRAIN_SIDE + ws.BRAIN_N * BRAIN, b'\x01')                 # the player's side: the squadmates' variant


def unit(e, x, y):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 1, 0]) + struct.pack('<H', e))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), int(y * 65536), 10 * 65536))
    g.write(o + 0x21, bytes([BRAIN]))


def bolt(e, rec, wtype, shooter, left=100, x=105.0):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 5, wtype]) + struct.pack('<H', rec))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), 100 * 65536, 10 * 65536))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.SHOOTER, struct.pack('<h', shooter))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.LEFT, struct.pack('<i', left))


def left(rec, lf):
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.LEFT, struct.pack('<i', lf))


def gone(e):
    g.write(MASTER + 0x25 * e, b'\x00')


class Q:
    pass


q = Q()
q.g, q.master, q.nent, q.data_dir = g, MASTER, NENT, None
q.own_snd = osd.OwnSounds(g)
w = ws.WorldSounds(q)
unit(HOST, 100, 100)
unit(GUEST, 101, 100)
unit(ENEMY, 140, 100)                                       # (far from the host, near enough to him: none here)
boom = [False]
real_place = ws.WorldSounds.place


def place(tab, e):                                          # (the fault: a step after own_shots, the shots' loop)
    if boom[0] and e == ENEMY:
        raise ValueError('injected')
    return real_place(tab, e)


w.place = place


def tick(dt=0.15):
    """one update; his shot starts queued in it (the queue emptied), and the fault if one"""
    clock.t += dt
    err = None
    try:
        w.tick(HOST, GUEST, {}, [], True)
    except ValueError as ex:
        err = ex
    shots = [x[1] for x in q.own_snd.queue if isinstance(x, tuple) and x[0] == 'shot']
    q.own_snd.queue = []
    return shots, err


# (a) a fault after own_shots: the next update does not sound his shots still flying again
tick()
bolt(10, 0, 7, GUEST)
check(tick()[0] == [2049], 'his bullet: a shot')
bolt(11, 1, 7, GUEST)
bolt(12, 2, 7, ENEMY)
boom[0] = True
s, err = tick()
check(s == [2049] and err is not None, 'his next bullet, and a fault after own_shots in the same update: %s %r'
      % (s, err))
check(11 in w.proj and 12 in w.proj, 'proj kept all the same (try / finally): %s' % sorted(w.proj))
boom[0] = False
left(0, 80)
left(1, 90)
check(tick()[0] == [], 'the next update: his bullets flying on, no shot sound again')
check(tick()[0] == [], 'and the one after: none')
# the fault on every update while his bullets fly: one sound each, no buzz
boom[0] = True
bolt(13, 3, 7, GUEST)
n, errs = [], []
for k in range(5):
    left(3, 100 - 5 * k)
    bolt(15 + k, 15 + k, 7, ENEMY)                          # (an enemy shot each update: the fault is reached)
    s, err = tick()
    n.append(s)
    errs.append(err is not None)
boom[0] = False
check(all(errs), 'the fault really raised at every update: %s' % errs)
check(n == [[2049], [], [], [], []], 'a fault at every update: his new bullet sounded once: %s' % n)
for k in range(5):
    gone(15 + k)

# (c) own_done alone: proj an update old (a fault before it was kept), the same projectile is not sounded again
for e in (10, 11, 12, 13):
    gone(e)
tick()
old = dict(w.proj)
bolt(14, 4, 7, GUEST)
check(tick()[0] == [2049], 'a bullet of his in slot 14: a shot')
check(w.own_done.get(14) == (7, 4), 'own_done: slot 14 -> (type 7, record 4): %s' % w.own_done)
w.proj = old                                            # (as if that update's proj had been lost)
left(4, 90)
check(tick()[0] == [], 'proj an update old: the same bullet in slot 14 not sounded again (own_done)')
left(4, 100)
check(tick()[0] == [2049], 'range left up again in that slot and record: a new bullet, a shot (renewed)')
gone(14)
tick()
check(14 not in w.own_done, 'the slot freed: forgotten (%s)' % w.own_done)
bolt(14, 4, 7, GUEST)
check(tick()[0] == [2049], 'a new bullet in that slot and record after it was free: a shot')
q.own_snd.later = []

# (b) coop_guest.py: every fault logged, one line every 5 s at most with how many since, the first with its traceback
gu = cg.Guest.__new__(cg.Guest)
gu.world_err_t, gu.world_err_n = None, 0


def fault(k):
    try:
        raise KeyError(k)
    except KeyError as ex:
        gu.world_fault(ex)


buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    fault(1)
first = buf.getvalue()
check('world / hit sounds' in first and '(1 since the last line)' in first and 'Traceback' in first,
      'the first fault: logged with its traceback: %r' % first[:120])
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    for k in range(6):
        clock.t += 0.5
        fault(2)                                         # (3 s: none logged)
    clock.t += 2.5
    fault(3)                                             # (5.5 s after the first: one line, 7 since)
out = buf.getvalue()
check(out.count('world / hit sounds') == 1 and '(7 since the last line)' in out and 'Traceback' not in out,
      'the next ones: one line 5 s on, with how many since, no traceback: %r' % out)
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    clock.t += 1.0
    fault(4)
check(buf.getvalue() == '', 'one more within 5 s: held back')
# the real except in sounds(): a fault of WorldSounds.tick counted there too (another type than the first: not once a
# type any more)
class Boom:
    def tick(self, *a):
        raise IndexError('injected')

    def __getattr__(self, name):
        return lambda *a, **k: False


class Stub:
    def __getattr__(self, name):
        return lambda *a, **k: [] if name in ('packets', 'voices', 'tick') else None


class Big:
    def __init__(self):
        self.m = bytearray(0x500000)

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.m[a:a + len(b)] = b


class Sock:
    def sendto(self, pk, to):
        pass


b = Big()
b.write(cg.VOICE_MAX, bytes([16]))
for k in range(16):
    b.write(cg.VOICES + cg.VOICE_N * k, b'\xff')
gu.g, gu.gid, gu.talkers, gu.line_cut, gu.private_said = b, 26, None, None, set()
gu.s, gu.snd_piece, gu.squad, gu.master, gu.nent = Sock(), True, [], 0x300000, 300
gu.voices, gu.voice_said, gu.raw_voices, gu.looped, gu.voices_t, gu.remote = {}, {}, {}, None, 0.0, False
gu.state, gu.step_ground, gu.line_kept, gu.fired_t, gu.laser_said = cg.OK, 0, {}, 0.0, None
gu.world_snd, gu.own_snd, gu.tgt, gu.voice = Boom(), osd.OwnSounds(b), Stub(), Stub()
gu.suit = lambda e: 0x310000
gu.own_steps = lambda me: []
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    n0 = gu.world_err_n
    gu.sounds(0)
    clock.t += 5.0
    gu.sounds(0)
out = buf.getvalue()
check(gu.world_err_n == 0 and "IndexError('injected')" in out and '(3 since the last line)' in out,
      "sounds(): WorldSounds.tick's fault logged with the count (%d held before): %r" % (n0, out))

# (d) TN_COOP_SHOT_VOICE_LOG: off by default, '1' on: the path's lines; at most one a path every 0.2 s
check(not osd.SHOT_LOG and os.environ.get('TN_COOP_SHOT_VOICE_LOG') is None, 'the shot voice log off by default')


def scene():
    """a start, a spread one scheduled and due, a send, a skip (sounded already), one dropped"""
    for e in range(10, 20):
        gone(e)
    tick()
    q.own_snd.packets()
    bolt(15, 5, 7, GUEST, x=103.0)
    bolt(16, 6, 7, GUEST, x=110.0)
    tick(dt=0.3)                                          # (two shots in one update: one now, one later)
    clock.t += 0.2
    q.own_snd.packets()                                   # (the send, the one due)
    w.proj = {}                                           # (an update lost: his bullets read as new again)
    left(5, 90)
    left(6, 90)
    tick()                                                # (skip: sounded already)
    bolt(17, 7, 7, GUEST, x=103.0)
    bolt(18, 8, 7, GUEST, x=110.0)
    tick(dt=0.3)
    clock.t += 0.3
    w.tick(HOST, 0, {}, [], True)                         # (his suit gone: the one due later dropped)
    q.own_snd.queue = []


buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    scene()
check('shot voice' not in buf.getvalue(), 'flag off: no line (%r)' % buf.getvalue()[:200])
osd.SHOT_LOG = True
osd._log_t.clear()
osd._log_n.clear()
w.own_gid = GUEST
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    scene()
out = buf.getvalue()
print(out.rstrip())
for path, what in (('start', 'n 2 of 2'), ('spread', 'scheduled 1'), ('spread', 'due 1'), ('send', 'collapsed'),
                   ('skip', 'sounded already'), ('spread', 'dropped 1')):
    check(any(l.startswith('coop: shot voice %s:' % path) and what in l for l in out.splitlines()),
          'flag on: a %s line with "%s"' % (path, what))
osd._log_t.clear()
osd._log_n.clear()
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    for _ in range(10):
        osd.shot_log('skip', 'x')
    clock.t += 0.25
    osd.shot_log('skip', 'y')
lines = buf.getvalue().splitlines()
check(len(lines) == 2 and lines[1].endswith('(9 held back)'), 'rate-limited per path, with how many held back: %s'
      % lines)
osd.SHOT_LOG = False

ws.time, osd.time, cg.time = real_time, real_otime, real_gtime
print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)
