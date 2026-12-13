# Offline check of coop_aim.py from_pick, kind 0 (nothing under his crosshair; no game, no port, needs numpy): his
# window's crosshair line in the pick's 3 floats (coop_fire_pick.gd, 14/12/2026) aims his shot along that line, not
# along the view the bridge has turned his suit to by then; zeros (an older window), a vector not of length 1, or a
# line outside his window's limits round that view (PICK_CONE, PICK_DOWN, PICK_UP): the view, as before. The other
# kinds are untouched (kind 2 checked: the ground point as sent). TN_COOP_PICK_LINE=0: the view.
# python live/test_coop_aim_line.py
import math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_aim_line')
import coop_aim  # noqa: E402
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class FakeGame:
    def read(self, addr, n):
        return b'\0' * n                                     # (no height map: heights() gives None)


class FakeCg:
    g, master, nent = FakeGame(), 0, 1


def pick(kind, ent, a, b, c):
    return bytes([kind]) + struct.pack('<H', ent) + struct.pack('<3f', a, b, c)


def unit(h, p):
    return (math.cos(h) * math.cos(p), math.sin(h) * math.cos(p), math.sin(p))


aim = coop_aim.GuestAim(FakeCg())
EYE = (200.0, 200.0, 12.0)
VIEW = unit(0.3, -0.1)
REACH = 60

# his crosshair 5 degrees left of the view the bridge has (he turned on since his last move came)
line = unit(0.3 + math.radians(5), -0.1)
got = aim.from_pick(pick(0, 0, *line), EYE, VIEW, REACH, (), 0.0)
want = tuple(e + v * REACH for e, v in zip(EYE, line))
check(got is not None and got[1] == 'pick nothing (his line)' and math.dist(got[0], want) < 1e-3,
      'kind 0 with his line: aimed along it at his weapon\'s range (%s)' % (got,))
off = math.dist(got[0], tuple(e + v * REACH for e, v in zip(EYE, VIEW)))
check(off > 5.0, 'kind 0: %.1f units at %d from where the view alone aimed (5 degrees)' % (off, REACH))

# looking down past the game's limit (0.9): his line 1.1 rad down, the bridge's pitch held at 0.9
got = aim.from_pick(pick(0, 0, *unit(0.3, -1.1)), EYE, unit(0.3, -0.9), REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing (his line)', 'kind 0: his look past the game\'s limit taken')

# an older window: zeros -> the view
got = aim.from_pick(pick(0, 0, 0.0, 0.0, 0.0), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing' and
      math.dist(got[0], tuple(e + v * REACH for e, v in zip(EYE, VIEW))) < 1e-6, 'kind 0 zeros (older window): the view')

# not of length 1 -> the view
got = aim.from_pick(pick(0, 0, *(v * 1.5 for v in line)), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing', 'kind 0, a vector of length 1.5: the view')

# outside his window's cone (30 degrees aside, the cone 20) -> the view
got = aim.from_pick(pick(0, 0, *unit(0.3 + math.radians(30), -0.1)), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing', 'kind 0, 30 degrees aside: the view')

# too far up (0.5 rad above, PICK_UP 0.35) -> the view
got = aim.from_pick(pick(0, 0, *unit(0.3, 0.4)), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing', 'kind 0, 0.5 rad above the view: the view')

# not finite -> None (the caller casts the view's line)
check(aim.from_pick(pick(0, 0, float('nan'), 0.0, 1.0), EYE, VIEW, REACH, (), 0.0) is None, 'kind 0 with a NaN: None')

# kind 2 unchanged: the ground point as sent
g = (EYE[0] + 10.0, EYE[1] + 3.0, 10.0)
got = aim.from_pick(pick(2, 0, *g), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick ground' and math.dist(got[0], g) < 1e-4, 'kind 2: the ground point as sent')

# switch off: the view
coop_aim.PICK_LINE = False
got = aim.from_pick(pick(0, 0, *line), EYE, VIEW, REACH, (), 0.0)
check(got is not None and got[1] == 'pick nothing', 'TN_COOP_PICK_LINE=0: the view')
coop_aim.PICK_LINE = True

print('%d failure(s)' % fails if fails else 'all ok')
sys.exit(1 if fails else 0)
