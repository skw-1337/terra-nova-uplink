# Offline check of the view at rest (no game, no port, nothing written): "rarely, with nobody moving, the view moves a
# few pixels by itself", on the host and on the guest (13/12/2026), and the phantom turn log that took arrow turns for
# phantom ones (host log 20:33:13).
#  1. turn_cause.py: an arrow held (E0 4B, the game's byte of 4B clear: the log's "[0,0,0,0]"), Q / D raw, a key TN+
#     moves onto a turn key, the game's own byte: known causes; Q moved by TN+ to a side step, W, nothing: none.
#  2. coop_guest.py game_eye (the real method, a fake memory): a suit standing still for ten minutes of the bridge's
#     ticks (200 a second), its record caught half written now and then and its pose's own small changes: the eye
#     never moves (eye_hold.py); with TN_EYE_HOLD off it does (as before). It crouches standing still: the eye goes
#     down within CONFIRM. It walks or turns: the eye as read at every tick, as before.
#  3. eye_hold.EyeHold as live_bridge.py oeil uses it (the host: place, heading, pitch): the same.
#   python live/test_view_drift.py
import os, random, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('view_drift')
import coop_guest as cg
import eye_hold
import turn_cause
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


# 1. the turn's known causes
tk = turn_cause.turn_key
check(tk([0xE04B], None, [0, 0, 0, 0]) != '', 'left arrow held (extended), the game\'s bytes clear: a known cause (%r)' % tk([0xE04B], None, [0, 0, 0, 0]))
check(tk([0xE04D, 0x11]) != '', 'right arrow held with W: a known cause')
check(tk([0x4B]) != '', 'keypad 4 held: a known cause')
check(tk([0x1E]) != '' and tk([0x20]) != '', 'Q / D held, no TN+ translation: known causes')
check(tk([0x1E], lambda k: 0x8000 | 0x1F if k == 0x1E else 0) == '', 'Q held, TN+ moves it to a side step: none')
check(tk([0x1E], lambda k: 0xC000 | 0x1F if k == 0x1E else 0) != '', 'Q held raw (TN+ word bit 14): the game\'s own turn key, a cause')
check(tk([0x10], lambda k: 0x8000 | 0x4D if k == 0x10 else 0) != '', 'a key TN+ moves onto a turn key: a cause')
check(tk([], None, [0, 0, 1, 0]) != '', 'the game\'s left arrow byte down: a cause')
check(tk([0x11, 0x2A], None, [0, 0, 0, 0]) == '' and tk([]) == '', 'W + Shift, or nothing: no cause (a real phantom turn still logged)')
check(tk([0xE048]) == '', 'up arrow (extended): no turn key')


# 2. the guest's eye, coop_guest.Guest.game_eye
class Mem:
    def __init__(self):
        self.b = {}

    def put(self, a, data):
        for i, c in enumerate(data):
            self.b[a + i] = c

    def read(self, a, n):
        return bytes(self.b.get(a + i, 0) for i in range(n))


MASTER, E, REC = 0x300000, 29, 7
T = [0.0]


def guest(on):
    gu = cg.Guest.__new__(cg.Guest)
    gu.g, gu.master, gu.eye_fixed, gu.oeil, gu.eyes, gu.eye = Mem(), MASTER, False, None, {}, 0.4
    gu.eye_hold = eye_hold.EyeHold(on=on, clock=lambda: T[0])
    return gu


def place(gu, x, y, z, h):
    e = MASTER + 0x25 * E
    gu.g.put(e + 3, struct.pack('<H', REC))
    gu.g.put(e + 0x0F, struct.pack('<3iH', int(x * 65536), int(y * 65536), int(z * 65536), h))


def pose(gu, x, y, z, up8, up9, dx9=0.0):
    s = cg.PBA + cg.PBA_N * REC
    gu.g.put(s + cg.J8, struct.pack('<3i', int(x * 65536), int(y * 65536), int((z + up8) * 65536)))
    gu.g.put(s + cg.J8 + 12, struct.pack('<3i', int((x + dx9) * 65536), int(y * 65536), int((z + up9) * 65536)))
    gu.g.put(s + cg.SUIT_KIND, struct.pack('<I', 1))


def still_run(on, seconds=600, hz=200):
    rng = random.Random(55)
    gu = guest(on)
    x, y, z = 200.0, 210.0, 12.0
    place(gu, x, y, z, 0x4000)
    zs = set()
    for i in range(int(seconds * hz)):
        T[0] = i / hz
        r = rng.random()
        if r < 0.002:                                       # (caught half written: the neck off by up to 3 cm)
            pose(gu, x, y, z, 0.15, 0.30 + rng.uniform(-0.03, 0.03), rng.uniform(-0.02, 0.02))
        elif r < 0.02:                                      # (the pose's own small changes)
            pose(gu, x, y, z, 0.15 + rng.uniform(-0.004, 0.004), 0.30 + rng.uniform(-0.004, 0.004))
        else:
            pose(gu, x, y, z, 0.15, 0.30)
        zs.add(round(gu.game_eye(E)[2], 6))
    return zs, gu


zs, gu = still_run(True)
check(len(zs) == 1, 'standing still 10 min (120000 ticks, torn and jittered reads): the guest\'s eye never moves (%d heights)' % len(zs))
zs_off, _ = still_run(False)
check(len(zs_off) > 50, 'TN_EYE_HOLD off: it moves, as before (%d heights)' % len(zs_off))

# he crouches, standing still: down within CONFIRM (+ two ticks of 5 ms: seen at the first, kept CONFIRM)
x, y, z = 200.0, 210.0, 12.0
z0 = gu.game_eye(E)[2]
pose(gu, x, y, z, 0.06, 0.16)
t0 = T[0]
seen = []
for i in range(1, 20):
    T[0] = t0 + i * 0.005
    seen.append((i * 0.005, gu.game_eye(E)[2]))
down = [t for t, ez in seen if ez < z0 - 0.1]
check(down and down[0] <= eye_hold.CONFIRM + 0.011, 'crouching still: the eye down after %.3f s (at most CONFIRM + two ticks, %.3f)' % (down[0] if down else -1, eye_hold.CONFIRM + 0.011))
check(seen[-1][1] < z0 - 0.1 and all(ez == seen[-1][1] for _, ez in seen[len(seen) // 2:]), '... and stays there')

# he stands up over 6 of the game's pictures (15 ms apart, read every 5 ms), 2.3 cm a picture: the eye follows from
# the second picture on, not up until the pose stops (before: each new value started CONFIRM again)
z_lo = gu.game_eye(E)[2]
t0 = T[0]
seen = []
for i in range(1, 31):
    T[0] = t0 + i * 0.005
    f = min((i - 1) // 3 + 1, 6) / 6                       # (picture n from read 3n - 2)
    pose(gu, x, y, z, 0.06 + 0.09 * f, 0.16 + 0.14 * f)
    seen.append((i * 0.005, gu.game_eye(E)[2]))
z_hi = seen[-1][1]
mid = [ez for t, ez in seen if abs(t - 0.045) < 1e-9][0]    # (picture 4 of 6 shown)
end = [ez for t, ez in seen if abs(t - 0.085) < 1e-9][0]    # (the second read of the last picture: a value is taken
# once a later read agrees with it, 7a)
check(z_hi - z_lo > 0.1 and mid - z_lo > 0.04, 'standing up over 6 pictures: the eye on its way at the 4th (%.3f of %.3f)' % (mid - z_lo, z_hi - z_lo))
check(abs(end - z_hi) < 1e-6, '... and up at the last picture (%.3f to go)' % (z_hi - end))

# he walks: the eye as read at every tick (the pose's changes too)
rng = random.Random(7)
same = True
for i in range(400):
    T[0] += 0.005
    x += 0.008
    place(gu, x, y, z, 0x4000)
    up9 = 0.30 + rng.uniform(-0.004, 0.004)
    pose(gu, x, y, z, 0.15, up9)
    k = cg.EYE_K.get(1, cg.EYE_K_ELSE)
    j8z, j9z = int((z + 0.15) * 65536), int((z + up9) * 65536)
    want = (j9z + (((j9z - j8z) * k) >> 16)) / 65536 - int(z * 65536) / 65536
    same = same and abs(gu.game_eye(E)[2] - (z + want)) < 1e-6
check(same, 'walking: the eye as read at every tick, as before')
# he turns on the spot: the same
same = True
for i in range(200):
    T[0] += 0.005
    place(gu, x, y, z, (0x4000 + 30 * (i + 1)) & 0xFFFF)
    up9 = 0.30 + rng.uniform(-0.004, 0.004)
    pose(gu, x, y, z, 0.15, up9)
    j8z, j9z = int((z + 0.15) * 65536), int((z + up9) * 65536)
    want = (j9z + (((j9z - j8z) * k) >> 16)) / 65536 - int(z * 65536) / 65536
    same = same and abs(gu.game_eye(E)[2] - (z + want)) < 1e-6
check(same, 'turning on the spot: the eye as read at every tick, as before')

# 3. the host's way (live_bridge.py oeil: d relative to the entity, where = place, heading, pitch)
hold = eye_hold.EyeHold(on=True, clock=lambda: T[0])
rng = random.Random(3)
where = ((200 << 16, 210 << 16, 12 << 16), 0x4000, -300)
outs = set()
for i in range(120000):
    T[0] = i / 200
    jit = rng.uniform(-0.03, 0.03) if rng.random() < 0.002 else rng.uniform(-0.004, 0.004) if rng.random() < 0.02 else 0.0
    outs.add(hold.take(29, where, (0.019, 0.0, 0.397 + jit)))
check(len(outs) == 1, 'the host standing still 10 min: his eye never moves (%d)' % len(outs))
T[0] += 0.005
check(hold.take(29, (where[0], where[1], -400), (0.019, 0.0, 0.401)) == (0.019, 0.0, 0.401), 'he looks down: the eye as read')
check(eye_hold.EyeHold(on=False).take(1, where, (0.0, 0.0, 0.5)) == (0.0, 0.0, 0.5), 'off: the eye as read')

# (laptop review, 7a) a value is taken only once a later read agrees with it (within DEAD), not by the time alone: the
# bridge's tick is longer than CONFIRM, so two different torn reads in a row, or any one during FOLLOW, were taken
REST = (0.019, 0.0, 0.397)
h2 = eye_hold.EyeHold(on=True, clock=lambda: T[0])
T[0] = 1000.0
h2.take(5, where, REST)
T[0] += 0.02
h2.take(5, where, (0.019, 0.0, 0.430))                      # (torn)
T[0] += 0.02
got = h2.take(5, where, (0.019, 0.0, 0.370))                # (torn again, otherwise: 0.06 from the first)
check(got == REST, 'two different torn reads in a row, a tick (20 ms) apart: not taken (%r)' % (got,))
T[0] += 0.02
check(h2.take(5, where, REST) == REST, '... the next read as before: held')
T[0] += 0.02
h2.take(5, where, (0.019, 0.0, 0.257))                      # (he crouches: 0.14 at once)
T[0] += 0.02
got = h2.take(5, where, (0.019, 0.0, 0.258))                # (read again, the same within DEAD)
check(got == (0.019, 0.0, 0.258), 'a crouch read twice, a tick apart: taken (%r)' % (got,))
T[0] += 0.01
got = h2.take(5, where, (0.019, 0.0, 0.300))                # (within FOLLOW: one torn read)
check(got == (0.019, 0.0, 0.258), 'within FOLLOW, a torn read alone: not taken (%r)' % (got,))
T[0] += 0.01
got = h2.take(5, where, (0.019, 0.0, 0.258))
check(got == (0.019, 0.0, 0.258), '... the next read back to it: held')
T[0] += 0.01
h2.take(5, where, (0.019, 0.0, 0.282))                      # (standing up over pictures, within FOLLOW)
T[0] += 0.005
got = h2.take(5, where, (0.019, 0.0, 0.283))
check(got == (0.019, 0.0, 0.283), 'within FOLLOW, a new value read twice: taken at once (%r)' % (got,))

# (laptop review, 7b) live_bridge.py cap_cle (the turn's cause for the phantom turn log), its own code (ast): a read
# that fails gives '' (no cause), but a SystemExit / Ctrl+C goes through (it caught BaseException)
import ast
BRIDGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py')
tree = ast.parse(open(BRIDGE, encoding='utf-8').read())
mod = ast.Module(body=[n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'cap_cle'], type_ignores=[])


class Boom:
    def __init__(self, ex): self.ex = ex
    def read(self, a, n): raise self.ex


env = dict(struct=struct, turn_cause=turn_cause, tnp_touches=lambda: True, KB_TNP_ON=0x469A10, KB_TNP_ACT=0x469B30,
           KB_PTR=0x100, d32=lambda a: 0, tenues={}, joueur=set())
exec(compile(mod, BRIDGE, 'exec'), env)
env['g'] = Boom(OSError('read failed'))
check(env['cap_cle']() == '', 'cap_cle: a read that fails: no cause')
env['g'] = Boom(SystemExit(3))
try:
    env['cap_cle']()
    check(False, 'cap_cle: a SystemExit goes through (not swallowed)')
except SystemExit:
    check(True, 'cap_cle: a SystemExit goes through (not swallowed)')

print('%s (%d failed)' % ('all passed' if not fails else 'FAILED', fails))
sys.exit(1 if fails else 0)
