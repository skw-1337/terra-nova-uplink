# Offline check of coop_guest.py jets (no game, no port): his jets' sound (the game's 1940) once while Space is held
# in the air, not again at each Space-up blip (JET_BLIPS); again after a real release and a new press, and after a
# landing and a new take-off.
# python live/test_coop_jets_sound.py
import os, struct, sys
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
ground = [False]
gu.near_ground = lambda e: ground[0]
gu.kick = lambda *a: None
gu.flush = lambda: None
gu.ceiling = lambda: None
gu.suit = lambda e: SUIT
now = [1000]
gu.clock = lambda: now[0]
gu.clk = None


def hold(ms, jets=True, step=20):
    for _ in range(ms // step):
        now[0] += step
        gu.push(jets)


cg.JET_BLIPS = True
hold(2000)
check(gu.jet_blip > cg.JET_BLIP0 + cg.JET_BLIP, 'Space held 2 s: the blips ran (next at %d ms)' % gu.jet_blip)
check(gu.own_snd.n == 1, 'Space held 2 s in the air: 1940 once (%d)' % gu.own_snd.n)
hold(100, False)
hold(1000)
check(gu.own_snd.n == 2, 'let go, pressed again in the air: once more (%d)' % gu.own_snd.n)
ground[0] = True
hold(500)
check(gu.own_snd.n == 2, 'held on the ground (kicks): none (%d)' % gu.own_snd.n)
ground[0] = False
hold(1500)
check(gu.own_snd.n == 3, 'still held, took off again: once more (%d)' % gu.own_snd.n)

print('FAILED %d' % fails if fails else 'all ok')
sys.exit(1 if fails else 0)
