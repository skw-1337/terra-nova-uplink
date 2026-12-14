# Offline check of coop_guest.py jets (no game, no port): his jets' sound (the game's 1940) once while Space is held
# in the air, not again at each Space-up blip (JET_BLIPS); not again at ground brushes / kick bounces in one hold nor at
# a Space up of the link under 2 s in the air (JET_SND_LAND); again after a real landing (Space held: over 300 ms on the
# ground) and a new take-off, after a Space up over 2 s, or a ground touch once
# it was up 250 ms (shorter: the link's); TN_COOP_JET_SND_LAND=0: as before.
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
gu.jet_lit = gu.jet_ignited = gu.jet_snd = False
gu.jet_ground = gu.jet_up = None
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
    gu.clk = gu.jet_n = gu.jet_air = gu.jet_ground = gu.jet_up = None
    gu.jet_lit = gu.jet_ignited = gu.jet_snd = False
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
check(cg.JET_SND_LAND, 'TN_COOP_JET_SND_LAND not set: on')

# the old checks, still true
fresh()
ground[0] = False
hold(2000)
check(gu.jet_blip > cg.JET_BLIP0 + cg.JET_BLIP, 'Space held 2 s: the blips ran (next at %d ms)' % gu.jet_blip)
check(gu.own_snd.n == 1, 'Space held 2 s in the air: 1940 once (%d)' % gu.own_snd.n)
ground[0] = True
hold(500)
check(gu.own_snd.n == 1, 'held on the ground (kicks): none (%d)' % gu.own_snd.n)
ground[0] = False
hold(1500)
check(gu.own_snd.n == 2, 'still held, took off again after 500 ms down: once more (%d)' % gu.own_snd.n)

# one hold, ground brushes and kick bounces: once (skw's bug)
fresh()
bounces(1, 100, 400)
bounces(10)
bounces(5, 280, 120)
bounces(5, 280, 420)
check(gu.own_snd.n == 1, 'one hold, 21 brushes / bounces up to 280 ms: 1940 once (%d)' % gu.own_snd.n)

# a real landing, then a new take-off
fresh()
bounces(1, 100, 600)
ground[0] = True
hold(400)
ground[0] = False
hold(600)
check(gu.own_snd.n == 2, 'held, landed 400 ms, took off: a second one (%d)' % gu.own_snd.n)
ground[0] = True
hold(200)
ground[0] = False
hold(600)
check(gu.own_snd.n == 2, 'then down 200 ms only: none (%d)' % gu.own_snd.n)

# Space up / down by the link in the air
fresh()
bounces(1, 100, 600)
for up in (60, 300, 1000, 1900):
    hold(up, False)
    hold(400)
check(gu.own_snd.n == 1, 'Space up in the air 60 / 300 / 1000 / 1900 ms, down again: no replay (%d)' % gu.own_snd.n)
hold(2100, False)
hold(600)
check(gu.own_snd.n == 2, 'Space up 2.1 s in the air: replay (%d)' % gu.own_snd.n)
hold(200, False)
ground[0] = True
hold(400, False)
ground[0] = False
hold(100, False)
hold(600)
check(gu.own_snd.n == 3, 'Space up 0.7 s with a 400 ms landing in it: replay (%d)' % gu.own_snd.n)
hold(100, False)
ground[0] = True
hold(200, False)
ground[0] = False
hold(100, False)
hold(600)
check(gu.own_snd.n == 4, 'Space up 0.4 s with a 200 ms touch in it: replay (%d)' % gu.own_snd.n)

# a quick hop: Space up, fell, under 300 ms on the ground with Space up, pressed again, took off
fresh()
bounces(1, 100, 600)
hold(1200, False)
ground[0] = True
hold(100, False)
hold(40)                                               # (pressed on the ground: the kick lifts him)
ground[0] = False
hold(600)
check(gu.own_snd.n == 2, 'Space up 1.2 s in the air, 100 ms down, pressed, took off: a new one (%d)' % gu.own_snd.n)
hold(260, False)                                       # (let go, fell: up 260 ms at the touch)
ground[0] = True
hold(20, False)
hold(40)
ground[0] = False
hold(600)
check(gu.own_snd.n == 3, 'Space up 260 ms in the air, one tick down, pressed, took off: a new one (%d)' % gu.own_snd.n)

# a one-tick Space up of the link (watchdog, stale pad) while he skims low in a hold: no replay (JET_UP_MIN)
fresh()
bounces(1, 100, 600)
for up in (16, 20, 40, 60):
    ground[0] = True
    hold(40)
    hold(up, False, step=up if up < 20 else 20)
    hold(40)
    ground[0] = False
    hold(600)
check(gu.own_snd.n == 1, 'one hold, Space up 16 / 20 / 40 / 60 ms of the link near the ground: no replay (%d)'
      % gu.own_snd.n)
ground[0] = True
hold(60, False)                                        # (a link Space up on landing, then held: the ground tick)
hold(40)
ground[0] = False
hold(600)
check(gu.own_snd.n == 1, 'Space up 60 ms on the ground, held again, took off: no replay (%d)' % gu.own_snd.n)
hold(280, False)
ground[0] = True
hold(20, False)
hold(40)
ground[0] = False
hold(600)
check(gu.own_snd.n == 2, 'Space up 300 ms with a ground touch at its end: replay (%d)' % gu.own_snd.n)

# a landing across the game clock's wrap (u32)
fresh(0xFFFFFFFF - 700)
bounces(1, 100, 400)
ground[0] = True
hold(400)
ground[0] = False
hold(600)
check(gu.own_snd.n == 2, 'landed 400 ms across the clock wrap, took off: a second one (%d)' % gu.own_snd.n)

# the log line: one per 1940, its why
fresh()
out = io.StringIO()
with contextlib.redirect_stdout(out):
    bounces(1, 100, 600)
    ground[0] = True
    hold(400)
    gu.jet_log = 0.0
    ground[0] = False
    hold(600)
    hold(2100, False)
    hold(600)                                          # (under 1 s after the last: held back, counted)
    for _ in range(20):
        bounces(1)
lines = out.getvalue().splitlines()
check(lines[:2] == ['guest: jets sound (press)', 'guest: jets sound (take-off)'], 'log: press, take-off %r' % lines)
check(len(lines) == 2 and gu.jet_log_n == 1, 'log: the third within 1 s held back (%d lines, %d back)'
      % (len(lines), gu.jet_log_n))
out = io.StringIO()
with contextlib.redirect_stdout(out):
    gu.jet_log -= 1.0                                  # (a second later, no new 1940: the held-back one told)
    hold(20)
    hold(20)
lines = out.getvalue().splitlines()
check(lines == ['guest: jets sound (+1 held back)'] and gu.jet_log_n == 0, 'log: a burst\'s end told once %r' % lines)
gu.jet_log_n, gu.jet_log, gu.gid = 2, 0.0, 0
out = io.StringIO()
with contextlib.redirect_stdout(out):
    hold(20)                                           # (no entity: the held-back ones still told)
lines = out.getvalue().splitlines()
gu.gid = 1
check(lines == ['guest: jets sound (+2 held back)'] and gu.jet_log_n == 0, 'log: told without an entity too %r' % lines)

# the log's why: a landing with Space up, then a press over 2 s later: still a take-off
fresh()
out = io.StringIO()
with contextlib.redirect_stdout(out):
    bounces(1, 100, 600)
    hold(200, False)
    ground[0] = True
    hold(2500, False)
    gu.jet_log = 0.0
    hold(40)
    ground[0] = False
    hold(600)
lines = out.getvalue().splitlines()
check(lines == ['guest: jets sound (press)', 'guest: jets sound (take-off)'] and gu.own_snd.n == 2,
      'log: landed with Space up, pressed 2.5 s later: take-off %r' % lines)

# TN_COOP_JET_SND_LAND=0: as before
cg.JET_SND_LAND = False
fresh()
bounces(5)
check(gu.own_snd.n == 5, 'gate 0: once a hop (%d)' % gu.own_snd.n)
fresh()
ground[0] = False
hold(1000)
hold(100, False)
hold(1000)
check(gu.own_snd.n == 2, 'gate 0: Space up 100 ms in the air: replay (%d)' % gu.own_snd.n)
cg.JET_SND_LAND = True

print('FAILED %d' % fails if fails else 'all ok')
sys.exit(1 if fails else 0)
