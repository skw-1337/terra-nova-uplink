# Offline check of coop_guest.py jets (no game, no port): his jets' sound (the game's 1940) as the game plays its
# player's (0x289241): at each thrust start, i.e. the first paid update in the air after a press or a Space-up drop
# (JET_BLIPS); not at ground brushes or a landing in one hold, not while the energy is short.
# python live/test_coop_jets_sound.py
import contextlib, io, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_jets_sound')
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0
SUIT = 0x1000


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


class Snd:
    def __init__(self):
        self.n = 0

    def jets(self):
        self.n += 1


class Voice:
    def fuel(self, *a):
        pass


g = Mem()
g.write(SUIT + cg.J_RATING, struct.pack('<H', 300))
g.write(SUIT + cg.J_FUEL, struct.pack('<H', 60000))
g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0x7FFFFFFF))
gu = cg.Guest.__new__(cg.Guest)
gu.g, gu.gid, gu.own_snd, gu.voice = g, 1, Snd(), Voice()
gu.jet_n = gu.jet_air = None
gu.jet_lit = gu.jet_ignited = False
gu.jet_why, gu.jet_log, gu.jet_log_n = 'press', 0.0, 0
ground = [False]
gu.near_ground = lambda e: ground[0]
gu.kick = lambda *a: None
gu.flush = lambda: None
gu.ceiling = lambda: None
gu.suit = lambda e: SUIT
now = [1000]
gu.clock = lambda: now[0] & 0xFFFFFFFF
gu.clk = None


def hold(ms, jets=True, step=20):
    for _ in range(ms // step):
        now[0] += step
        gu.push(jets)


def fresh(start=1000):
    """a new mission for him: on the ground, Space up, nothing played"""
    now[0] = start
    gu.clk = gu.jet_n = gu.jet_air = None
    gu.jet_lit = gu.jet_ignited = False
    gu.jet_why, gu.jet_log, gu.jet_log_n = 'press', 0.0, 0
    gu.own_snd.n = 0
    g.write(SUIT + cg.J_FUEL, struct.pack('<H', 60000))   # (full tank and energy: the checks above burn them)
    g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0x7FFFFFFF))
    ground[0] = True
    hold(100, False)


def bounces(n, on=60, off=420):
    """Space held: n hops (on ms brushing the ground, then off ms in the air)"""
    for _ in range(n):
        ground[0] = True
        hold(on)
        ground[0] = False
        hold(off)


cg.JET_BLIPS = True


def drops_in(t0, t1):
    """the guest's Space-up drops of one press whose clock times fall in (t0, t1] (ms since the press)"""
    return sum(1 for b in range(cg.JET_BLIP0, t1 + 1, cg.JET_BLIP) if b > t0)


# a press in the air, held 2 s: one at the thrust start (after the 200 ms ignition), one after each later drop
fresh()
ground[0] = False
hold(2000)
check(gu.own_snd.n == 1 + drops_in(220, 2000), 'held 2 s in the air: 1940 at the start and after each drop (%d, want %d)'
      % (gu.own_snd.n, 1 + drops_in(220, 2000)))
n = gu.own_snd.n
hold(4000)
check(gu.own_snd.n - n == 8, 'held 4 s more: one a drop, 8 (%d)' % (gu.own_snd.n - n))

# no drops (TN_COOP_JET_BLIPS=0): once a press
cg.JET_BLIPS = False
fresh()
ground[0] = False
hold(3000)
check(gu.own_snd.n == 1, 'no drops, held 3 s: once (%d)' % gu.own_snd.n)
hold(200, False)
hold(600)
check(gu.own_snd.n == 2, 'no drops, let go 200 ms in the air, pressed: a new one at once (%d)' % gu.own_snd.n)

# ground brushes and a landing in one hold (no drop in between): the thrust is not reset there, nothing new
fresh()
ground[0] = False
hold(600)
n = gu.own_snd.n
bounces(6, 60, 300)
ground[0] = True
hold(1500)
ground[0] = False
hold(800)
check(gu.own_snd.n == n, 'no drops: 6 brushes, 1.5 s landed, took off, all in one hold: nothing new (%d)' % (gu.own_snd.n - n))
cg.JET_BLIPS = True

# held on the ground (the kicks only): nothing; a drop there then a take-off: one at the thrust start
fresh()
hold(1000)
check(gu.own_snd.n == 0, 'held 1 s on the ground: none (%d)' % gu.own_snd.n)
ground[0] = False
hold(240)
check(gu.own_snd.n == 1, 'took off: one after the ignition (%d)' % gu.own_snd.n)
hold(100)
check(gu.own_snd.n == 2, 'and one after the next drop (%d)' % gu.own_snd.n)

# a short tap from the ground (kick, never in the air): none
fresh()
hold(120)
hold(1000, False)
check(gu.own_snd.n == 0, 'tap 120 ms on the ground: none (%d)' % gu.own_snd.n)

# energy short: the game cannot pay the drop's update, so its thrust stays on and nothing new plays (measured
# 17/12/2026: 1940 at each drop until the pool is empty, then none in 2 s more of the hold); with energy again, the
# next drop restarts it
fresh()
ground[0] = False
hold(400)
n = gu.own_snd.n
g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0))
hold(2000)
check(gu.own_snd.n == n, 'energy empty, held 2 s in the air: none (%d)' % (gu.own_snd.n - n))
g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0x7FFFFFFF))
hold(40)
check(gu.own_snd.n == n, 'energy back, no drop yet: none (%d)' % (gu.own_snd.n - n))
hold(500)
check(gu.own_snd.n == n + 1, 'energy back, the next drop: one (%d)' % (gu.own_snd.n - n))
g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0))
hold(200, False)
hold(300)
check(gu.own_snd.n == n + 1, 'energy empty, let go 200 ms and pressed again: none (thrust still on) (%d)'
      % (gu.own_snd.n - n))
g.write(SUIT + cg.EN_CUR, struct.pack('<i', 0x7FFFFFFF))
hold(40, False)
hold(40)
check(gu.own_snd.n == n + 2, 'with energy, let go and pressed: one (%d)' % (gu.own_snd.n - n))

# taps in the air: one each press
fresh()
ground[0] = False
hold(240)
for _ in range(3):
    hold(200, False)
    hold(200)
check(gu.own_snd.n == 4, '4 presses of 200 ms in the air: 4 (%d)' % gu.own_snd.n)

# the log line: its why, one a second at most
fresh()
ground[0] = False
out = io.StringIO()
with contextlib.redirect_stdout(out):
    hold(240)
    gu.jet_log = 0.0
    hold(1000)
lines = out.getvalue().splitlines()
check(lines[:2] == ['guest: jets sound (press)', 'guest: jets sound (restart)'], 'log: press, restart %r' % lines)
check(len(lines) == 2 and gu.jet_log_n >= 1, 'log: the next within 1 s held back (%d lines, %d back)'
      % (len(lines), gu.jet_log_n))
out = io.StringIO()
gu.jet_log -= 1.0
gu.jet_log_n, gu.gid = 2, 0
with contextlib.redirect_stdout(out):
    hold(20)                                           # (no entity: the held-back ones still told)
gu.gid = 1
lines = out.getvalue().splitlines()
check(lines == ['guest: jets sound (+2 held back)'] and gu.jet_log_n == 0, 'log: told without an entity too %r' % lines)

print('FAILED %d' % fails if fails else 'all ok')
sys.exit(1 if fails else 0)
