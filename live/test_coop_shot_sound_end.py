# Offline check of TN_COOP_SHOT_SOUND_END (coop_world_sound.py SHOT_END; no game, no port). A shot of the guest frozen
# by the bridge (range left 0, its place set to its target's) and brought nearer his suit is not a new bullet (renewed):
# his shot voice (23) is not started again at each update (rig, weapons QA v4: a missile of his heard 8 s on); the
# update its range left first reads 0 his shot voice ends, once, when it still plays that shot's sound. A new bullet in
# the same slot and record (range left up again) and a live one nearer him with the same range left are still new;
# TN_COOP_SHOT_SOUND_END=0: as before.
# python live/test_coop_shot_sound_end.py
import contextlib, io, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_shot_sound_end')
import coop_world_sound as ws
import coop_own_sound as osd
test_guard.seal()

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


MASTER, NENT, HOST, GUEST, BRAIN = 0x200000, 24, 1, 2, 5
g = Mem()
g.write(ws.W_SOUNDS + ws.W_REC * 7 + 2, struct.pack('<H', 2049))    # weapon 7's shot sound
g.write(ws.BRAIN_SIDE + ws.BRAIN_N * BRAIN, b'\x01')                 # the player's side: the squadmates' variant (+13)


def unit(e, x, y):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 1, 0]) + struct.pack('<H', e))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), int(y * 65536), 10 * 65536))
    g.write(o + 0x21, bytes([BRAIN]))


def shot(e, rec, left, x, shooter=GUEST, wtype=7):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 5, wtype]) + struct.pack('<H', rec))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), 100 * 65536, 10 * 65536))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.SHOOTER, struct.pack('<h', shooter))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.LEFT, struct.pack('<i', left))


def gone(e):
    g.write(MASTER + 0x25 * e, b'\x00')


class Clock:
    t = 1000.0

    def time(self):
        return self.t


clock = Clock()
real_time, ws.time = ws.time, clock
real_otime, osd.time = osd.time, clock


class Q:
    pass


q = Q()
q.g, q.master, q.nent, q.data_dir = g, MASTER, NENT, None
q.own_snd = osd.OwnSounds(g)
w = ws.WorldSounds(q)
unit(HOST, 100, 100)
unit(GUEST, 101, 100)
STOP = b'E' + bytes([osd.SHOT_VOICE])


def tick(dt=0.15):
    """(his shot starts this update, the stops of his shot voice in tick's packets)"""
    clock.t += dt
    q.own_snd.queue = []
    out = w.tick(HOST, GUEST, {}, [], True)
    shots = [x[1] for x in q.own_snd.queue if isinstance(x, tuple) and x[0] == 'shot']
    return shots, sum(1 for p in out if p == STOP)


def reset():
    for e in range(8, 20):
        gone(e)
    tick()
    tick()


check(ws.SHOT_END, 'TN_COOP_SHOT_SOUND_END on by default')
check(osd.SHOT_VOICE == 23, 'his shot voice: 23')
tick()
tick()

# (1) a missile of his, then frozen on a target close to him (range left 0, its place the target's), the target
# closing in on him: not renewed, his shot voice ended once
shot(10, 5, 100, 112.0)
check(tick() == ([2049], 0), 'his missile: a shot')
shot(10, 5, 60, 110.0)
check(tick() == ([], 0), 'flying on (range left down): nothing')
shot(10, 5, 0, 103.0)
r = tick()
check(r == ([], 1), 'frozen at range 0 and set onto its target 7 units nearer him: no shot, his shot voice ended once: %s'
      % (r,))
log = io.StringIO()
rs = []
with contextlib.redirect_stdout(log):
    for x in (102.5, 102.0, 101.6):
        shot(10, 5, 0, x)
        rs.append(tick())
check(rs == [([], 0)] * 3, 'frozen, its target closing in on him (3 updates): not renewed, not stopped again: %s' % (rs,))
check('guest renewed' not in log.getvalue(), '... and no renewed line logged')
check(not any(e[1] == 7 for e in w.recent), '... and no impact from it while frozen (not counted as gone)')
shot(10, 5, -1, 101.5)
check(tick() == ([], 0), 'retired (range -1) and nearer still: nothing')
reset()

# (2) a new bullet in the same slot and record (range left up again): still renewed, logged
shot(11, 6, 100, 110.0)
check(tick()[0] == [2049], 'a bullet of his in slot 11')
shot(11, 6, 40, 108.0)
tick()
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(11, 6, 100, 106.0)
    r = tick()
check(r == ([2049], 0), 'a new one in the same slot and record (range left up again): renewed, a shot')
check('renewed (slot 11, record 6, range left 40 -> 100' in log.getvalue(), '... and logged: %r' % log.getvalue())
w.renew_t = -1e9
reset()

# (3) a live bullet (range left above 0) the same but nearer him: renewed as before
shot(12, 7, 100, 108.0)
check(tick()[0] == [2049], 'a bullet of his read as it was fired')
with contextlib.redirect_stdout(io.StringIO()):
    shot(12, 7, 100, 106.0)
    r = tick()
check(r == ([2049], 0), 'the same slot, record and range left (above 0), 2 units nearer him: renewed')
# the log at most once a RENEW_LOG
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(12, 7, 100, 104.0)
    tick(0.1)
    shot(12, 7, 100, 103.0)
    tick(0.1)
check(log.getvalue().count('guest renewed') == 0, 'renewed again within RENEW_LOG of the last line: not logged')
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(12, 7, 100, 102.0)
    tick(1.0)
check(log.getvalue().count('guest renewed') == 1 and '2 in all' not in log.getvalue() and '3 in all' in log.getvalue(),
      'a second later: one line, with the count since the last: %r' % log.getvalue())
reset()

# (4) no stop when the voice plays another shot's sound since: a newer bullet of his, then the older one hits
shot(13, 8, 100, 110.0)
tick()
shot(14, 9, 100, 110.0)
check(tick()[0] == [2049], 'a second bullet of his (the shot voice now its sound)')
shot(13, 8, 0, 103.0)
check(tick() == ([], 0), 'the first one hits: the voice not ended (it plays the second one\'s)')
shot(14, 9, 0, 104.0)
check(tick() == ([], 1), 'the second one hits: ended once')
reset()

# (5) no stop once that sound is over (1 s without RESSOUND.RES), nor for a shot first read already at 0
shot(15, 10, 100, 110.0)
tick()
for _ in range(10):
    tick()
shot(15, 10, 0, 103.0)
check(tick() == ([], 0), 'hit after its sound is over: nothing to end')
reset()
shot(16, 11, 0, 103.0)
check(tick() == ([2049], 0), 'a shot of his first read already frozen (hit within one update): its sound, not ended')
shot(16, 11, 0, 102.0)
check(tick() == ([], 0), '... then nearer at range 0: nothing')
reset()

# (6) TN_COOP_SHOT_SOUND_END=0: as before (a frozen shot nearer him renewed each update, no stop)
ws.SHOT_END = False
shot(17, 12, 100, 112.0)
tick()
shot(17, 12, 0, 103.0)
check(tick() == ([], 0), 'gate off: frozen (range left down to 0): no shot, no stop')
with contextlib.redirect_stdout(io.StringIO()):
    shot(17, 12, 0, 102.5)
    r1 = tick()
    shot(17, 12, 0, 102.0)
    r2 = tick()
check(r1 == ([2049], 0), 'gate off: at range 0, its target closing in on him: renewed (the old way)')
check(r2 == ([2049], 0), 'gate off: ... and again the next update')
ws.SHOT_END = True
reset()

osd.time = real_otime
ws.time = real_time
print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)
