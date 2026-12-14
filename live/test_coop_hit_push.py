# Offline check of the knockback added to the co-op guest's handed hits (coop_unit_hits.push, from UnitHits.tick and
# coop_guest.versus_hits; no game, no port). The game pushes the target's body after every unit-contact HIT (0x2D9892 /
# FR 0x2D99E2 -> 0x2F0CA5 -> 0x313B30): k = 8 x W_TABLE[type] +0x20, X = vx * k, Y = vy * k, Z = vz * k / 4 rounded
# toward 0 (32-bit), added to PHYS + 0xA0 x slot +0x38/+0x3C/+0x40. Here: the values as the game's instructions give
# them (an emulation of its imul / sar / shl / sbb / sar, negative vz and wrap included), written once per handed hit
# (not again while G_HIT waits, nor on the retire), on units and suits with a body only, never with TN_COOP_HIT_PUSH=0.
# python live/test_coop_hit_push.py   (numpy for coop_guest: not with python -I)
import io, os, struct, sys
from contextlib import redirect_stdout
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_hit_push')
import coop_unit_hits as cu
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0
T = [1000.0]
cu.clock = lambda: T[0]
GT = [5000]
M32 = 0xFFFFFFFF


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Mem:
    def __init__(self):
        self.m = {}
        self.writes = []

    def read(self, a, n):
        if a == cu.CLOCK:
            return struct.pack('<I', GT[0] & M32)[:n]
        return bytes(self.m.get(a + k, 0) for k in range(n))

    def write(self, a, b):
        self.writes.append((a, bytes(b)))
        for k, v in enumerate(b):
            self.m[a + k] = v


MASTER, NENT, HOST, GUEST, UNIT, SHOT, REC = 0x200000, 24, 1, 2, 7, 10, 3
HANDLE, SLOT, TYPE, PBYTE = 5, 3, 9, 0x20
PHYS_AT = cu.PHYS + cu.PHYS_N * SLOT + cu.PHYS_V


def fx(v):
    return int(round(v * 65536))


def s32(v):
    v &= M32
    return v - 0x100000000 if v & 0x80000000 else v


def game_knock(v, b):
    """the game's instructions at 0x2D9892 (FR 0x2D99E2), step by step on 32-bit registers"""
    ebx = (b << 3) & M32                                   # mov bl, [eax+0x20]; shl ebx, 3
    edx = (s32(v[2]) * s32(ebx)) & M32                     # imul edx, ebx  (vz)
    eax = edx
    edx = M32 if edx & 0x80000000 else 0                   # sar edx, 0x1f
    cf = (edx >> 30) & 1                                   # shl edx, 2: CF = the last bit out (bit 30 of edx)
    edx = (edx << 2) & M32
    eax = (eax - edx - cf) & M32                           # sbb eax, edx
    z = s32(eax) >> 2                                      # sar eax, 2
    x = s32(v[0] * s32(ebx))                               # imul edx, ebx  (vx)
    y = s32(v[1] * s32(ebx))                               # imul esi, ebx  (vy)
    return x, y, z


def put(g, e, cls, x, y, z, rec=0, body=0, etype=0):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, cls, etype]) + struct.pack('<h', rec))
    g.write(o + 0x0F, struct.pack('<3i', fx(x), fx(y), fx(z)))
    g.write(o + cu.BODY, bytes([body]))


def body(g, handle=HANDLE, slot=SLOT, phys=(1000, -2000, 0x7FFFFFF0)):
    g.write(cu.BODY_SLOT + 4 * handle, struct.pack('<i', slot))
    if 0 <= slot < 0x60:
        g.write(cu.PHYS + cu.PHYS_N * slot + cu.PHYS_V, struct.pack('<3i', *phys))


def shot(g, x, v=(0x123456, -0x234567, -0x45679), rec=REC, shooter=GUEST, left=100, z=10.3, b=PBYTE):
    put(g, SHOT, 5, x, 100.0, z, rec, etype=TYPE + 1)        # (its entity's type byte: not the one the push reads)
    r = cu.PROJ + cu.PROJ_N * rec
    g.write(r + 6, struct.pack('<h', shooter))
    g.write(r + cu.V, struct.pack('<3i', *v))
    g.write(r + cu.LEFT, struct.pack('<i', left))
    g.write(r + cu.W_TYPE, struct.pack('<h', TYPE))
    g.write(cu.W_TABLE + cu.W_N * TYPE + cu.W_PUSH, bytes([b]))
    g.write(cu.W_TABLE + cu.W_N * (TYPE + 1) + cu.W_PUSH, bytes([0x7F]))


def phys(g, slot=SLOT):
    return struct.unpack('<3i', g.read(cu.PHYS + cu.PHYS_N * slot + cu.PHYS_V, 12))


def phys_writes(g):
    return [w for w in g.writes if cu.PHYS <= w[0] < cu.PHYS + cu.PHYS_N * 0x60]


def quiet(f, *a):
    with redirect_stdout(io.StringIO()):
        return f(*a)


def hit(g):
    return g.read(cg.G_HIT, 8)


class CG:
    def __init__(self, g):
        self.g, self.master, self.gid, self.nent = g, MASTER, GUEST, NENT


def later(dt, frames=1):
    T[0] += dt
    GT[0] += 33 * frames


# --- the formula, as the game's instructions ---
for v, b in [((0, 0, -5), 0), ((3, -7, -1), 1), ((0x10000000, -0x10000001, -0x10000003), 0x20),
             ((0x7FFFFFFF, -0x80000000, 0x7FFFFFFF), 0xFF), ((123, 456, -789), 0x13), ((-1, 1, -3), 0x81)]:
    check(cu.knock(v, 8 * b) == game_knock(v, b), 'knock%s, push byte %#x: as the game (%s)' % (v, b, game_knock(v, b),))
check(cu.knock((0, 0, -5), 1) == (0, 0, -1) and cu.knock((0, 0, -4), 1) == (0, 0, -1) and cu.knock((0, 0, -3), 1)
      == (0, 0, 0) and cu.knock((0, 0, 5), 1) == (0, 0, 1), 'Z / 4 rounded toward 0 (-5 -> -1, -3 -> 0, 5 -> 1)')
check(cu.knock((0x10000000, 0, 0), 0x100)[0] == 0 and cu.knock((0x01000001, 0, 0), 0x100)[0] == 0x100,
      'X wraps at 32 bits as the game\'s imul')


def unit_case(cls=1, handle=HANDLE, slot=SLOT, **kw):
    g = Mem()
    put(g, GUEST, 2, 90.0, 100.0, 10.0)
    put(g, UNIT, cls, 100.0, 100.0, 10.0, body=handle)
    body(g, HANDLE, slot)
    shot(g, 98.0, **kw)
    u = cu.UnitHits(CG(g))
    u.on, u.freeze = True, True
    u.aimed('unit %d' % UNIT)
    quiet(u.tick)
    move = MASTER + 0x25 * SHOT + 0x0F
    g.write(move, struct.pack('<i', fx(102.0)))           # its step crosses the unit's body
    quiet(u.tick)                                          # frozen
    return g, u


# --- his shot on a unit (UnitHits): pushed once, when the hit is handed ---
V0 = (0x123456, -0x234567, -0x45679)
g, u = unit_case()
before = phys(g)
check(hit(g)[0] == 0 and phys(g) == (1000, -2000, 0x7FFFFFF0), 'crossing (frozen): no push yet')
g.writes = []
out = io.StringIO()
with redirect_stdout(out):
    u.tick()                                               # handed
want = tuple(s32(o + d) for o, d in zip(before, game_knock(V0, PBYTE)))
check(hit(g)[0] == 1 and phys(g) == want, 'handed: the body pushed by X, Y, Z as the game (%s)' % (want,))
check(len(phys_writes(g)) == 1, 'handed: one write of the three i32')
check(phys(g)[2] == s32(0x7FFFFFF0 + game_knock(V0, PBYTE)[2]), 'the add wraps at 32 bits')
check('push on %d' % UNIT in out.getvalue(), 'a line said')
g.writes = []
for _ in range(3):
    later(0.02)
    quiet(u.tick)                                          # G_HIT not taken yet: nothing again
check(not phys_writes(g), 'G_HIT not yet taken: no second push')
g.write(cg.G_HIT, b'\x00')
for _ in range(12):
    later(0.05)
    quiet(u.tick)
check(not phys_writes(g) and struct.unpack('<i', g.read(cu.PROJ + cu.PROJ_N * REC + cu.LEFT, 4))[0] == -1,
      'taken and retired (range -1): no push on the retire')
check(phys(g) == want and u.n == 1, 'one push for one hit')

# the guards: nothing written
for what, kw in [('class 3 (not a unit nor a suit)', dict(cls=3)), ('class 5', dict(cls=5))]:
    g, u = unit_case(**kw)                                 # (not in UNIT_BODY: no hit handed at all, so no push)
    p0 = phys(g)
    g.writes = []
    quiet(u.tick)
    check(hit(g)[0] == 0 and not phys_writes(g) and phys(g) == p0, 'guard, %s: no hit handed, no push' % what)
for what, kw in [('body handle 0', dict(handle=0)), ('slot 0x60', dict(slot=0x60)), ('slot -1', dict(slot=-1))]:
    g, u = unit_case(**kw)
    p0 = phys(g)
    g.writes = []
    quiet(u.tick)
    check(hit(g)[0] == 1 and not phys_writes(g) and phys(g) == p0, 'guard, %s: hit handed, no push' % what)
g, u = unit_case(b=0)
g.writes = []
quiet(u.tick)
check(hit(g)[0] == 1 and not phys_writes(g), 'a weapon with push 0: nothing written')

saved = cu.PUSH
cu.PUSH = False
g, u = unit_case()
p0 = phys(g)
g.writes = []
quiet(u.tick)
check(hit(g)[0] == 1 and not phys_writes(g) and phys(g) == p0, 'TN_COOP_HIT_PUSH=0: hit handed, no push')
cu.PUSH = saved

# the freeze leaves v alone (the push reads the same v after it)
g, u = unit_case()
check(struct.unpack('<3i', g.read(cu.PROJ + cu.PROJ_N * REC + cu.V, 12)) == V0, 'the freeze does not change v')

# a shot the ground ended in the same tick (direct weapon, handed unfrozen): pushed too
g = Mem()
put(g, GUEST, 2, 90.0, 100.0, 10.0)
put(g, UNIT, 1, 100.0, 100.0, 10.0, body=HANDLE)
body(g)
shot(g, 98.0)
g.write(cu.W_TABLE + cu.W_N * (TYPE + 1) + 7, b'\x00')    # (its entity's type: a direct weapon)
u = cu.UnitHits(CG(g))
u.on, u.freeze = True, True
u.aimed('unit %d' % UNIT)
quiet(u.tick)
g.write(MASTER + 0x25 * SHOT + 0x0F, struct.pack('<i', fx(102.0)))
g.write(cu.PROJ + cu.PROJ_N * REC + cu.LEFT, struct.pack('<i', 0))
p0 = phys(g)
quiet(u.tick)
quiet(u.tick)
check(hit(g)[0] == 1 and phys(g) == tuple(s32(o + d) for o, d in zip(p0, game_knock(V0, PBYTE))),
      'after the ground (direct, unfrozen): pushed as well')


# --- versus: his shot on the host (coop_guest.versus_hits) ---
def versus_case(cls=2):
    g = Mem()
    put(g, HOST, cls, 100.0, 100.0, 10.0, body=HANDLE)
    put(g, GUEST, 2, 90.0, 100.0, 10.0)
    body(g)
    shot(g, 98.0, z=11.0)
    v = cg.Guest.__new__(cg.Guest)
    v.g, v.master, v.gid, v.nent = g, MASTER, GUEST, NENT
    v.shots, v.hits, v.retire = {}, [], []
    v.vs_rec, v.vs_pending = {}, {}
    quiet(v.versus_hits, HOST)
    g.write(MASTER + 0x25 * SHOT + 0x0F, struct.pack('<i', fx(102.0)))
    quiet(v.versus_hits, HOST)                             # crossing: frozen, queued
    return g, v


saved_f = cu.FREEZE
cu.FREEZE = True
g, v = versus_case()
p0 = phys(g)
check(hit(g)[0] == 0 and phys(g) == p0, 'versus crossing: no push yet')
g.writes = []
quiet(v.versus_hits, HOST)
want = tuple(s32(o + d) for o, d in zip(p0, game_knock(V0, PBYTE)))
check(hit(g)[0] == 1 and phys(g) == want and len(phys_writes(g)) == 1, 'versus handed: the host pushed once, as the game')
g.writes = []
for _ in range(3):
    later(0.02)
    quiet(v.versus_hits, HOST)
g.write(cg.G_HIT, b'\x00')
for _ in range(12):
    later(0.05)
    quiet(v.versus_hits, HOST)
check(not phys_writes(g) and phys(g) == want, 'versus: no push while waiting nor on the retire')
cu.PUSH = False
g, v = versus_case()
p0 = phys(g)
quiet(v.versus_hits, HOST)
check(hit(g)[0] == 1 and phys(g) == p0, 'versus, TN_COOP_HIT_PUSH=0: no push')
cu.PUSH = True
g, v = versus_case(cls=3)
p0 = phys(g)
quiet(v.versus_hits, HOST)
check(hit(g)[0] == 1 and phys(g) == p0, 'versus, target class 3: no push')
cu.PUSH = saved
cu.FREEZE = saved_f

check(cu.PUSH == (os.environ.get('TN_COOP_HIT_PUSH') != '0'), 'TN_COOP_HIT_PUSH: on unless 0')
print('FAILS: %d' % fails if fails else 'ALL OK')
sys.exit(1 if fails else 0)
