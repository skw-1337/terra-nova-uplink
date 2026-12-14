# Offline check of TN_COOP_SHOT_SOUND_END (coop_world_sound.py SHOT_END; no game, no port). A shot of the guest frozen
# by the bridge (range left 0, its place set to its target's) and brought nearer his suit is not a new bullet (renewed):
# his shot voice (23) is not started again at each update (rig, weapons QA v4: a missile of his heard 8 s on). His shot
# voice is never ended by this path (no 'E' 23: the game lets a shot's sound play out after its impact). A new bullet in
# the same slot and record (range left up again: not logged) and a live one nearer him with the same range left
# (renewed by distance: logged, at most once a second) are still new; TN_COOP_SHOT_SOUND_END=0: as before, no log.
# (Known limit, coop_world_sound.py: a new bullet in the same slot and record that hits within one update reads like
# the frozen shot of (1), range left 0 twice, and gets no shot sound.)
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
stops = 0                                                            # 'E' 23 in tick's packets, all updates


def tick(dt=0.15):
    """(his shot starts this update, the stops of his shot voice in tick's packets)"""
    global stops
    clock.t += dt
    q.own_snd.queue = []
    out = w.tick(HOST, GUEST, {}, [], True)
    shots = [x[1] for x in q.own_snd.queue if isinstance(x, tuple) and x[0] == 'shot']
    n = sum(1 for p in out if p == STOP)
    stops += n
    return shots, n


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
# closing in on him: not renewed, his shot voice not ended
shot(10, 5, 100, 112.0)
check(tick() == ([2049], 0), 'his missile: a shot')
shot(10, 5, 60, 110.0)
check(tick() == ([], 0), 'flying on (range left down): nothing')
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(10, 5, 0, 103.0)
    r = tick()
check(r == ([], 0), 'frozen at range 0 and set onto its target 7 units nearer him: no shot, his shot voice not ended: %s'
      % (r,))
rs = []
with contextlib.redirect_stdout(log):
    for x in (102.5, 102.0, 101.6):
        shot(10, 5, 0, x)
        rs.append(tick())
check(rs == [([], 0)] * 3, 'frozen, its target closing in on him (3 updates): not renewed, not stopped: %s' % (rs,))
check('guest renewed' not in log.getvalue(), '... and no renewed line logged')
check(not any(e[1] == 7 for e in w.recent), '... and no impact from it while frozen (not counted as gone)')
shot(10, 5, -1, 101.5)
check(tick() == ([], 0), 'retired (range -1) and nearer still: nothing')
reset()

# (2) a new bullet in the same slot and record (range left up again, his machine gun): still renewed, not logged
shot(11, 6, 100, 110.0)
check(tick()[0] == [2049], 'a bullet of his in slot 11')
shot(11, 6, 40, 108.0)
tick()
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(11, 6, 100, 106.0)
    r = tick()
check(r == ([2049], 0), 'a new one in the same slot and record (range left up again): renewed, a shot')
check('guest renewed' not in log.getvalue(), '... and not logged (normal play): %r' % log.getvalue())
reset()

# (3) a live bullet (range left above 0) the same but nearer him: renewed as before, logged as a distance renewal
shot(12, 7, 100, 108.0)
check(tick()[0] == [2049], 'a bullet of his read as it was fired')
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(12, 7, 100, 106.0)
    r = tick()
check(r == ([2049], 0), 'the same slot, record and range left (above 0), 2 units nearer him: renewed')
check('renewed by distance (slot 12, record 7, range left 100, 2.00 units nearer' in log.getvalue(),
      '... and logged as a distance renewal: %r' % log.getvalue())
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
w.renew_t = -1e9
reset()

# (3b) review of 14/12/2026 ("the distance is to his suit, which moves too"): the drop is measured from the shot's two
# places to his suit's place now, so a shot that did not move has a drop of 0 whatever he does. Two updates in one
# game tick (his shot not moved, range left the same) while he moves at speed: not renewed. A bullet flying on read
# with its old range left (moved away from him): not renewed. A replacement (the same range left above 0, another
# place, nearer him): renewed, logged.
shot(18, 13, 100, 110.0)
check(tick()[0] == [2049], 'a bullet of his in slot 18')
log = io.StringIO()
with contextlib.redirect_stdout(log):
    rs = []
    for gx in (103.0, 105.0, 107.0):                                 # he jets towards it, 2 units an update
        unit(GUEST, gx, 100)
        rs.append(tick())
check(rs == [([], 0)] * 3, 'he moves fast, his shot the same (range left, place): not renewed: %s' % (rs,))
check('guest renewed' not in log.getvalue(), '... and nothing logged: %r' % log.getvalue())
unit(GUEST, 101, 100)
tick()
with contextlib.redirect_stdout(log):
    shot(18, 13, 100, 111.5)                                         # flew on, read with its old range left
    r = tick()
check(r == ([], 0), 'moved away from him with its range left the same (read between two game ticks): not renewed')
w.renew_t = -1e9
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(18, 13, 100, 107.5)                                         # a new one nearer his gun, the same range left
    r = tick()
check(r == ([2049], 0), 'a replacement (same range left above 0, another place, nearer him): renewed')
check('renewed by distance (slot 18, record 13, range left 100, 4.00 units nearer' in log.getvalue(),
      '... and logged: %r' % log.getvalue())
# his shot spent (range 0, not moving), he comes towards it and past it; then moved onto him: never renewed
shot(18, 13, 0, 104.0)
tick()
log = io.StringIO()
with contextlib.redirect_stdout(log):
    rs = []
    for gx in (106.0, 105.0, 104.5):
        unit(GUEST, gx, 100)
        rs.append(tick())
    shot(18, 13, 0, 104.2)                                           # and a frozen one moved onto him: never
    rs.append(tick())
check(rs == [([], 0)] * 4, 'spent (range 0), he comes towards it, or it moves nearer: never renewed: %s' % (rs,))
check('guest renewed' not in log.getvalue(), '... and nothing logged')
unit(GUEST, 101, 100)
w.renew_t = -1e9
reset()

# (4) his shots hitting (range left first 0) never end his shot voice, close or not, while its sound plays
shot(13, 8, 100, 110.0)
tick()
shot(14, 9, 100, 110.0)
check(tick()[0] == [2049], 'a second bullet of his')
shot(13, 8, 0, 103.0)
check(tick() == ([], 0), 'the first one hits: the voice not ended')
shot(14, 9, 0, 104.0)
check(tick() == ([], 0), 'the second one hits: the voice not ended')
reset()
shot(15, 10, 100, 101.5)
check(tick() == ([2049], 0), 'a close shot of his')
shot(15, 10, 0, 101.2)
check(tick() == ([], 0), '... hits at once, its sound still playing: not clipped (no stop)')
reset()

# (5) a shot of his first read already frozen (hit within one update): its sound; then nearer at range 0: nothing
shot(16, 11, 0, 103.0)
check(tick() == ([2049], 0), 'a shot of his first read already frozen (hit within one update): its sound')
shot(16, 11, 0, 102.0)
check(tick() == ([], 0), '... then nearer at range 0: nothing')
reset()

# (6) TN_COOP_SHOT_SOUND_END=0: as before (a frozen shot nearer him renewed each update, no stop, no log)
ws.SHOT_END = False
shot(17, 12, 100, 112.0)
tick()
shot(17, 12, 0, 103.0)
check(tick() == ([], 0), 'gate off: frozen (range left down to 0): no shot, no stop')
log = io.StringIO()
with contextlib.redirect_stdout(log):
    shot(17, 12, 0, 102.5)
    r1 = tick()
    shot(17, 12, 0, 102.0)
    r2 = tick()
check(r1 == ([2049], 0), 'gate off: at range 0, its target closing in on him: renewed (the old way)')
check(r2 == ([2049], 0), 'gate off: ... and again the next update')
check('guest renewed' not in log.getvalue(), 'gate off: no renewed line logged')
reset()
shot(17, 12, 100, 110.0)
tick()
unit(GUEST, 103.0, 100)
r = tick()
check(r == ([], 0), 'gate off: he moves fast towards his unmoved shot (range left above 0): not renewed either '
      '(drop 0): %s' % (r,))
unit(GUEST, 101, 100)
ws.SHOT_END = True
reset()

check(stops == 0, "no 'E' %d sent by this path in any update: %d" % (osd.SHOT_VOICE, stops))

osd.time = real_otime
ws.time = real_time
print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)
