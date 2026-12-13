# Offline check of coop_zones.py on a fake game memory (no game, no port): the guest's group place is written whole
# (+0x12 words and +0x16 16.16, as the game's 0x2571D8 does for a standing group), only when it changed; the old
# whole-units write with TN_COOP_ZONES_FINE=0; state changes summed, not told one by one; his brain's square kept on
# his suit (TN_COOP_BRAIN_SQUARE=0: not).
# python live/test_coop_zones.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_zones')
import coop_zones as cz
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

MASTER = 0x3C3240
GID, BRAIN, GRP = 26, 9, 8


class Mem:
    def __init__(self):
        self.m = {}
        self.writes = []

    def read(self, a, n):
        return bytes(self.m.get(a + i, 0) for i in range(n))

    def write(self, a, b):
        self.writes.append((a, bytes(b)))
        for i, c in enumerate(b):
            self.m[a + i] = c


class Guest:
    pass


def setup():
    g = Mem()
    gu = Guest()
    gu.g, gu.master, gu.gid = g, MASTER, GID
    e = MASTER + 0x25 * GID
    g.write(e + 0x21, bytes([BRAIN]))
    g.write(cz.BRAINS + cz.BRAIN_N * BRAIN + 6, bytes([GRP]))
    a = cz.GROUPS + cz.GROUP_N * GRP
    g.write(a + cz.G_USED, b'\x01')
    g.write(a + cz.G_COUNT, b'\x01')
    g.write(a + cz.G_STATE, b'\x01')
    g.write(a + cz.G_PLACE, struct.pack('<2h2i', 100, 200, 100 << 16, 200 << 16))
    g.writes.clear()
    return g, gu, e, a


def suit(g, e, x, y):
    g.write(e + 0x0F, struct.pack('<2i', int(x * 65536), int(y * 65536)))
    g.writes.clear()


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(('ok   ' if ok else 'FAIL ') + what)
        fails += 0 if ok else 1

    logs = []
    g, gu, e, a = setup()
    z = cz.ZonePlace(gu, log=logs.append)
    z.on, z.fine = True, True
    if cz.TOL:                                   # (state 1: same whole units, under 0.05 off: the game keeps it itself)
        suit(g, e, 100.01, 200.02)
        z.tick()
        check(not g.writes, 'state 1, 0.02 off: nothing written (the tolerance)')
        suit(g, e, 100.5, 200.25)
        z.tick()
        check(len(g.writes) == 1, 'state 1, 0.5 off: written (never 0.05 off when a path starts)')
        g.writes.clear()
        g.write(a + cz.G_PLACE + 4, struct.pack('<2i', 100 << 16, 200 << 16))   # (the game moves it 0.5 off again)
        g.writes.clear()
        z.tick()
        check(not g.writes, 'a second drift within 0.25 s: not written (no tug of war)')
        z.drift_t -= 1.0
        z.tick()
        check(len(g.writes) == 1 and z.drifts == 2, 'after 0.25 s: written, 2 drift writes counted')
        g.writes.clear()
        g.write(a + cz.G_STATE, b'\x02')
        suit(g, e, 100.51, 200.25)
        g.writes.clear()
        z.tick()
        check(len(g.writes) == 1, 'state 1 -> 2: written once on the change, 0.01 off')
        g.write(a + cz.G_STATE, b'\x01')
        z.tick()
        g.writes.clear()
        suit(g, e, 100.52, 200.25)
        g.write(a + cz.G_STATE, b'\x02')
        g.writes.clear()
        z.tick()
        w = struct.unpack_from('<2h2i', g.read(a + cz.G_PLACE, 12))
        check(w == (100, 200, int(100.52 * 65536), int(200.25 * 65536)), 'state 2, 0.52 off: place written whole: %r' % (w,))
        check(len(g.writes) == 1 and g.writes[0][0] == a + cz.G_PLACE and len(g.writes[0][1]) == 12, 'one 12-byte write')
        g.writes.clear()
        suit(g, e, 100.53, 200.26)
        z.tick()
        check(not g.writes, 'state 2, 0.01 off: nothing written (under 0.05)')
        g.write(a + cz.G_STATE, b'\x01')
        suit(g, e, 100.5, 200.25)
        g.write(a + cz.G_PLACE, struct.pack('<2h2i', 100, 200, int(100.5 * 65536), int(200.25 * 65536)))
        z.tick()
        z.flips = 0                              # (the two state changes above are not the ones counted below)
        g.write(a + cz.G_PLACE, struct.pack('<2h2i', 99, 199, 99 << 16, 199 << 16))   # (the game puts it a unit off)
        g.writes.clear()
    else:
        suit(g, e, 100.5, 200.25)
    z.tick()
    w = struct.unpack_from('<2h2i', g.read(a + cz.G_PLACE, 12))
    check(w == (100, 200, int(100.5 * 65536), int(200.25 * 65536)), 'place written whole: %r' % (w,))
    check(len(g.writes) == 1 and g.writes[0][0] == a + cz.G_PLACE and len(g.writes[0][1]) == 12, 'one 12-byte write')
    g.writes.clear()
    z.tick()
    check(not g.writes, 'nothing written when the place is already his suit')
    for k in range(8):                       # the group flips between hold and move
        g.write(a + cz.G_STATE, bytes([2 - (k & 1)]))
        z.tick()
    told = [l for l in logs if 'in AI group' in l]
    check(len(told) == 1, 'the group told once, not on each state change (%d lines)' % len(told))
    check(z.flips == 8, 'state changes counted: %d' % z.flips)
    z.sum_t -= cz.SUM_EVERY
    z.tick()
    check(any('8 state changes' in l for l in logs), 'summary line')
    check(z.flips == 0, 'counter reset after the summary')
    # the old whole-units write
    g, gu, e, a = setup()
    z = cz.ZonePlace(gu, log=lambda *x: None)
    z.on, z.fine = True, False
    suit(g, e, 103.75, 201.5)
    z.tick()
    check(g.writes == [(a + cz.G_PLACE, struct.pack('<2h', 103, 201))], 'TN_COOP_ZONES_FINE=0: whole units only')
    suit(g, e, 103.25, 201.75)
    z.tick()
    check(not g.writes, 'TN_COOP_ZONES_FINE=0: no write within the same unit')
    # a shared group: left to the game
    g, gu, e, a = setup()
    g.write(a + cz.G_COUNT, b'\x02')
    g.writes.clear()
    z = cz.ZonePlace(gu, log=lambda *x: None)
    z.on, z.fine = True, True
    suit(g, e, 110, 210)
    z.tick()
    check(not g.writes, 'a group he shares: nothing written')

    # his brain's square (+0x0E / +0x10) kept on his suit, as 0x24D5B8 does for every other soldier
    g, gu, e, a = setup()
    ba = cz.BRAINS + cz.BRAIN_N * BRAIN
    g.write(ba + cz.B_ENT, struct.pack('<H', GID))
    g.write(ba + cz.B_SQUARE, struct.pack('<2h', 264, 338))
    suit(g, e, 300.75, 350.5)
    logs = []
    z = cz.ZonePlace(gu, log=logs.append)
    z.on, z.fine, z.square = True, True, True
    z.tick()
    sq = struct.unpack_from('<2h', g.read(ba + cz.B_SQUARE, 4))
    check(sq == (300, 350), 'brain square on his suit: %r' % (sq,))
    check(any('brain %d square' % BRAIN in l for l in logs), 'told once')
    g.writes.clear()
    z.tick()
    check(all(w[0] != ba + cz.B_SQUARE for w in g.writes), 'not written again while it is his suit\'s')
    g.write(ba + cz.B_ENT, struct.pack('<H', GID + 1))
    g.write(ba + cz.B_SQUARE, struct.pack('<2h', 1, 2))
    z.tick()
    check(struct.unpack_from('<2h', g.read(ba + cz.B_SQUARE, 4)) == (1, 2), 'a brain that is not his suit\'s: untouched')
    g.write(ba + cz.B_ENT, struct.pack('<H', GID))
    z.square = False
    z.tick()
    check(struct.unpack_from('<2h', g.read(ba + cz.B_SQUARE, 4)) == (1, 2), 'TN_COOP_BRAIN_SQUARE=0: untouched')
    print('%d failure(s)' % fails)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
