# Offline check of the freeze of the co-op guest's shot on the unit it hits (coop_unit_hits.py, and coop_guest.py
# versus_hits for his shots on the host in 1v1; no game, no port). 14/12/2026 rig QA: his explosive weapons did 5-8 %
# more damage than the host's: his shot flew on after the crossing until the retire and met the ground, a second blast.
# Now, as soon as it crosses: its range 0 and the unit's x, y, z on it (the game's own impact); the unit's place again
# when the hit is handed; range -1 once the game took it. A slot reused by another entity or record, a spent shot: not
# frozen, not handed, not retired. TN_COOP_HIT_FREEZE=0 (freeze off): the writes as before.
# Range 0 already at the crossing (the ground ended it in that bridge tick): a direct weapon's hit handed unfrozen, an
# explosive's skipped and logged. The retire (range -1) once the game's clock changed twice (two frames) AND RETIRE_WAIT
# (0.15 s) passed since the tick that read G_HIT back at 0, never before (a bridge tick later can still be the game's same
# frame: its blast not spawned yet), on a clock of ours and a game clock in the fake memory; a paused game (clock still)
# never retires; his next shot frozen in the same slot and record (queued or handed) is not retired by the old one's
# wait; a new shot in a slot marked 'done' (another record, or range back above 0) is tracked.
# python live/test_coop_hit_freeze.py   (numpy for coop_guest: not with python -I)
import io, os, struct, sys
from contextlib import redirect_stdout
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_hit_freeze')
import coop_unit_hits as cu
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0
T = [1000.0]                         # the retire's clock (coop_unit_hits.clock), moved by hand
cu.clock = lambda: T[0]
TICK = 1 / 60                        # a bridge tick
GT = [5000]                          # the game's clock (ms) in every fake memory (coop_unit_hits.CLOCK)
AUTO = [True]                        # later() moves it too (a game frame per call); False: frame() by hand


def later(dt):
    T[0] += dt
    if AUTO[0]:
        GT[0] += max(1, int(dt * 1000))


def frame(n=1):
    """n game frames (its clock moves; ours does not)"""
    GT[0] += 33 * n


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
            return struct.pack('<I', GT[0] & 0xFFFFFFFF)[:n]
        return bytes(self.m.get(a + k, 0) for k in range(n))

    def write(self, a, b):
        self.writes.append(a)
        for k, v in enumerate(b):
            self.m[a + k] = v


MASTER, NENT, HOST, GUEST, UNIT, SHOT, REC, OTHER = 0x200000, 24, 1, 2, 7, 10, 3, 4


def fx(v):
    return int(round(v * 65536))


def put(g, e, cls, x, y, z, rec=0):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, cls, 0]) + struct.pack('<h', rec))
    g.write(o + 0x0F, struct.pack('<3i', fx(x), fx(y), fx(z)))
    g.write(o + 0x1B, struct.pack('<3H', 0x1234, 0x0567, 0x0089))   # heading, pitch, +0x1F: never copied


def shot(g, x, rec=REC, shooter=GUEST, left=100, z=10.3):
    put(g, SHOT, 5, x, 100.0, z, rec)
    g.write(cu.PROJ + cu.PROJ_N * rec + 6, struct.pack('<h', shooter))
    g.write(cu.PROJ + cu.PROJ_N * rec + cu.LEFT, struct.pack('<i', left))


def kind(g, blast, t=5):
    """his shot of weapon type t (its entity's byte +2); W_TABLE[t] + 7: its blast type (0: a direct weapon)"""
    g.write(MASTER + 0x25 * SHOT + 2, bytes([t]))
    g.write(cu.W_TABLE + cu.W_N * t + 7, bytes([blast]))


def ended(g, rec=REC):
    """the ground ended it in this bridge tick: range 0"""
    g.write(cu.PROJ + cu.PROJ_N * rec + cu.LEFT, struct.pack('<i', 0))


def said(f, *a):
    out = io.StringIO()
    with redirect_stdout(out):
        f(*a)
    return out.getvalue()


def move(g, e, x):
    g.write(MASTER + 0x25 * e + 0x0F, struct.pack('<i', fx(x)))


def left(g, rec=REC):
    return struct.unpack('<i', g.read(cu.PROJ + cu.PROJ_N * rec + cu.LEFT, 4))[0]


def pos(g, e):
    return g.read(MASTER + 0x25 * e + 0x0F, 12)


def orient(g, e):
    return g.read(MASTER + 0x25 * e + 0x1B, 6)


def hit(g):
    return g.read(cg.G_HIT, 8)


class CG:
    def __init__(self, g):
        self.g, self.master, self.gid, self.nent = g, MASTER, GUEST, NENT


def quiet(f, *a):
    with redirect_stdout(io.StringIO()):
        f(*a)


def unit_case(freeze=True):
    g = Mem()
    put(g, GUEST, 2, 90.0, 100.0, 10.0)
    put(g, UNIT, 1, 100.0, 100.0, 10.0)
    shot(g, 98.0)
    u = cu.UnitHits(CG(g))
    u.on, u.freeze = True, freeze
    u.aimed('unit %d' % UNIT)
    quiet(u.tick)                                    # his new shot, before the unit
    move(g, SHOT, 102.0)                             # its step crosses the unit's body
    return g, u


# --- his shot on the unit he aims at (UnitHits) ---
g, u = unit_case()
check(left(g) == 100 and hit(g)[0] == 0, 'before the crossing: his shot untouched, no hit')
o0 = orient(g, SHOT)
quiet(u.tick)
check(left(g) == 0, 'crossing: its range 0 at once (it moves no more)')
check(pos(g, SHOT) == pos(g, UNIT), "crossing: the unit's x, y, z on it at once")
check(orient(g, SHOT) == o0, 'crossing: its heading / pitch / +0x1F kept (not the unit\'s)')
check(hit(g)[0] == 0, 'crossing: the hit waits for the next tick (queued)')
move(g, UNIT, 100.5)                                 # the unit moves before the hit is handed
quiet(u.tick)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', UNIT, 0, SHOT), 'next tick: the hit handed (unit, his shot)')
check(pos(g, SHOT) == pos(g, UNIT), "handed: the unit's place on it again (it had moved)")
check(left(g) == 0 and u.n == 1, 'handed: still frozen, one hit')
g.write(cg.G_HIT, b'\x00')                           # the game took it
later(TICK)
quiet(u.tick)
check(left(g) == 0, 'taken: not retired in the tick that reads G_HIT 0 (its blast spawns at the frame\'s end)')
early = True
for k in range(8):                                   # the bridge's next ticks, all before RETIRE_WAIT
    later(TICK)
    quiet(u.tick)
    early = early and left(g) == 0
check(early and len(u.pending) == 1, 'taken: not retired a tick later, nor in the ticks before 0.15 s')
later(cu.RETIRE_WAIT - 8 * TICK - 0.001)             # just under 0.15 s since the take
quiet(u.tick)
check(left(g) == 0, 'taken: not retired just under 0.15 s')
later(0.001 + 1e-6)                                  # 0.15 s since the take (+1 us: float sums)
quiet(u.tick)
check(left(g) == -1 and u.pending == [], 'taken: retired (range -1) once 0.15 s passed')
quiet(u.tick)
check(hit(g)[0] == 0 and u.n == 1, 'no second hit for the same shot')

# reused before the hand: another entity in the slot, or the same slot on another record / shooter
for what, redo in (('a unit in the slot', lambda g: put(g, SHOT, 1, 101.0, 100.0, 10.0)),
                   ('another record', lambda g: shot(g, 101.0, rec=OTHER, left=50)),
                   ('another shooter', lambda g: g.write(cu.PROJ + cu.PROJ_N * REC + 6, struct.pack('<h', 9)))):
    g, u = unit_case()
    quiet(u.tick)                                    # crossing: frozen, queued
    redo(g)
    n = len(g.writes)
    quiet(u.tick)
    check(hit(g)[0] == 0 and u.n == 0, 'reused before the hand (%s): no hit handed' % what)
    check(len(g.writes) == n, 'reused before the hand (%s): nothing written' % what)

# reused before the retire
g, u = unit_case()
quiet(u.tick)
quiet(u.tick)                                        # handed
shot(g, 101.0, rec=OTHER, left=50)                   # the slot now another shot (another record)
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)
quiet(u.tick)
check(left(g, OTHER) == 50 and left(g, REC) == 0, 'reused before the retire: neither record touched')

# reused between the tick that reads G_HIT 0 and the retire a tick later
g, u = unit_case()
quiet(u.tick)
quiet(u.tick)                                        # handed
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)                                        # taken: the retire RETIRE_WAIT later
check(left(g) == 0, 'pending retire: nothing in the tick that reads G_HIT 0')
later(0.1)
quiet(u.tick)
shot(g, 101.0, rec=OTHER, left=50)                   # the slot now another shot, during the wait
later(0.1)
quiet(u.tick)
check(left(g, OTHER) == 50 and left(g, REC) == 0 and u.pending == [],
      'reused during the wait: neither record touched once it is over, retire dropped')

# his next shot given the SAME slot and record during the wait (rapid fire): it flies (range > 0), never retired
g, u = unit_case()
quiet(u.tick)
quiet(u.tick)
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)
later(0.05)
quiet(u.tick)                                        # (a game frame: one clock change)
shot(g, 95.0, rec=REC, shooter=GUEST, left=100)      # the game freed it and gave his new shot the same record
later(0.12)
quiet(u.tick)
check(left(g) == 100 and u.pending == [], 'same slot and record reused during the wait: his new shot keeps its range')

# a hit handed while the last one's retire waits: each retired on its own time
g, u = unit_case()
quiet(u.tick)
quiet(u.tick)                                        # handed
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)                                        # taken at T
check(left(g) == 0, 'own time: the first shot waits')
later(0.1)
quiet(u.tick)
check(left(g) == 0, 'own time: still waiting at 0.1 s')
later(0.05 + 1e-6)
quiet(u.tick)
check(left(g) == -1, 'own time: retired at 0.15 s')

# reused before the crossing is seen: the slot taken by another shooter's projectile
g, u = unit_case()
g.write(cu.PROJ + cu.PROJ_N * REC + 6, struct.pack('<h', 9))
p0 = pos(g, SHOT)
quiet(u.tick)
quiet(u.tick)
check(left(g) == 100 and pos(g, SHOT) == p0 and hit(g)[0] == 0, "another's projectile: not frozen, no hit")

# range 0 already when it crosses (the ground ended it in that bridge tick): an explosive weapon
cu._said.clear()
n0 = dict(cu.after_ground)
g, u = unit_case()
kind(g, 3)
ended(g)
p0 = pos(g, SHOT)
out = said(u.tick)
n = len(g.writes)
out += said(u.tick)
check(pos(g, SHOT) == p0 and hit(g)[0] == 0 and left(g) == 0 and len(g.writes) == n,
      'ground first, explosive: not moved, no hit (no second blast), nothing written')
check('guest: hit after the ground (explosive, skipped)' in out, 'ground first, explosive: logged')
check(cu.after_ground['explosive, skipped'] == n0['explosive, skipped'] + 1, 'ground first, explosive: counted')
g, u = unit_case()                                   # the line rate-limited
kind(g, 3)
ended(g)
out = said(u.tick)
check(out.count('hit after the ground') == 0 and cu.after_ground['explosive, skipped'] == n0['explosive, skipped'] + 2,
      'ground first, explosive again at once: counted, line not repeated')

# the same with a direct weapon: its hit handed, unfrozen
g, u = unit_case()
kind(g, 0)
ended(g)
p0 = pos(g, SHOT)
out = said(u.tick)
check(pos(g, SHOT) == p0 and left(g) == 0 and hit(g)[0] == 0, 'ground first, direct: not frozen (not moved), queued')
check('hit after the ground (direct, handed)' in out and cu.after_ground['direct, handed'] == n0['direct, handed'] + 1,
      'ground first, direct: logged and counted')
move(g, UNIT, 100.5)
quiet(u.tick)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', UNIT, 0, SHOT) and pos(g, SHOT) == p0 and u.n == 1,
      'ground first, direct: the hit handed (its W+5), his shot not moved')
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)
check(left(g) == 0, 'ground first, direct: not retired in the tick that reads G_HIT 0')
later(TICK)
quiet(u.tick)
check(left(g) == 0, 'ground first, direct: not retired a tick later')
later(cu.RETIRE_WAIT)
quiet(u.tick)
check(left(g) == -1, 'ground first, direct: retired once 0.15 s passed')

# retired already (range -1) when it crosses: nothing
g, u = unit_case()
g.write(cu.PROJ + cu.PROJ_N * REC + cu.LEFT, struct.pack('<i', -1))
n = len(g.writes)
quiet(u.tick)
quiet(u.tick)
check(hit(g)[0] == 0 and len(g.writes) == n, 'retired shot: no hit, nothing written')

# freeze off: the old writes (no range 0, no move; the hit handed, then range -1)
g, u = unit_case(freeze=False)
p0 = pos(g, SHOT)
quiet(u.tick)
check(left(g) == 100 and pos(g, SHOT) == p0, 'freeze off: crossing writes nothing')
move(g, UNIT, 100.5)
quiet(u.tick)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', UNIT, 0, SHOT) and pos(g, SHOT) == p0,
      'freeze off: the hit handed, his shot not moved')
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)
check(left(g) == -1, 'freeze off: retired (range -1)')

# the retire in game frames (the game's clock moved by hand from here)
AUTO[0] = False


def taken_case():
    """his shot frozen on the unit, handed, and taken (the tick that reads G_HIT 0)"""
    g, u = unit_case()
    quiet(u.tick)
    quiet(u.tick)
    g.write(cg.G_HIT, b'\x00')
    quiet(u.tick)
    return g, u


g, u = taken_case()
later(0.5)
quiet(u.tick)
check(left(g) == 0, 'frames: not retired with the game clock still, 0.5 s on')
frame()
later(TICK)
quiet(u.tick)
check(left(g) == 0 and len(u.pending) == 1, 'frames: not retired after one game clock change')
frame()
later(TICK)
quiet(u.tick)
check(left(g) == -1 and u.pending == [], 'frames: retired after two game clock changes (and 0.15 s)')

g, u = taken_case()
still = True
for k in range(300):                                 # 5 s of bridge ticks, the game paused
    later(TICK)
    quiet(u.tick)
    still = still and left(g) == 0
check(still and len(u.pending) == 1, 'paused game (clock still): never retired')

g, u = taken_case()                                  # a fast game: two frames in 40 ms, under the 0.15 s floor
for k in range(2):
    frame()
    later(0.02)
    quiet(u.tick)
check(left(g) == 0, 'floor: two frames but under 0.15 s: not retired yet')
later(0.2)
quiet(u.tick)
check(left(g) == -1, 'floor: retired once 0.15 s passed too')

g, u = taken_case()                                  # a slow game: 0.15 s is one frame
later(0.3)
frame()
quiet(u.tick)
check(left(g) == 0, 'slow game: 0.3 s but one frame: not retired')
frame()
quiet(u.tick)
check(left(g) == -1, 'slow game: retired at the second frame')

# his next shot in the SAME slot and record, frozen while the old one waits: queued (the game busy with another hit)
for busy in (True, False):
    g, u = taken_case()
    if busy:
        g.write(cg.G_HIT, b'\x01')                   # another hit not taken yet: his next one stays queued
    later(0.05)
    shot(g, 98.0, rec=REC, shooter=GUEST, left=100)  # the game freed the record and gave it to his next shot
    u.aimed('unit %d' % UNIT)
    quiet(u.tick)
    move(g, SHOT, 102.0)
    later(0.05)
    quiet(u.tick)                                    # it crosses: frozen (range 0), queued
    frame()
    later(0.1)
    quiet(u.tick)                                    # (not busy: handed here, in self.retire)
    where = 'queued' if busy else 'handed'
    check(left(g) == 0 and ((SHOT, UNIT, REC, GUEST, True) in u.queue if busy else (SHOT, REC, GUEST) in u.retire),
          'next shot in the same slot and record: frozen and %s' % where)
    frame()
    later(0.1)
    quiet(u.tick)                                    # the old shot's wait is over
    check(left(g) == 0 and u.pending == [],
          'next shot %s: not retired by the old shot\'s wait (its -1 skipped, that wait dropped)' % where)
    if busy:
        g.write(cg.G_HIT, b'\x00')
        quiet(u.tick)
        check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', UNIT, 0, SHOT) and u.n == 2,
              'next shot queued: its hit handed after')

# a new shot in a slot marked done, on another record: tracked and hit
g, u = taken_case()
frame()
quiet(u.tick)
frame()
later(0.2)
quiet(u.tick)                                        # the first retired
shot(g, 98.0, rec=OTHER, left=60)
u.aimed('unit %d' % UNIT)
quiet(u.tick)
move(g, SHOT, 102.0)
quiet(u.tick)
check(left(g, OTHER) == 0 and [q[:3] for q in u.queue] == [(SHOT, UNIT, OTHER)],
      'new shot in a done slot (another record): tracked, frozen and queued')

# freeze off: a done slot stays done (as before)
g, u = unit_case(freeze=False)
quiet(u.tick)
quiet(u.tick)
g.write(cg.G_HIT, b'\x00')
quiet(u.tick)
shot(g, 98.0, rec=OTHER, left=60)
u.aimed('unit %d' % UNIT)
quiet(u.tick)
move(g, SHOT, 102.0)
quiet(u.tick)
quiet(u.tick)
check(left(g, OTHER) == 60 and u.queue == [] and u.n == 1, 'freeze off: a done slot stays done (as before)')
AUTO[0] = True


# --- versus: his shot on the host (coop_guest.versus_hits) ---
def versus_case():
    g = Mem()
    put(g, HOST, 2, 100.0, 100.0, 10.0)
    put(g, GUEST, 2, 90.0, 100.0, 10.0)
    shot(g, 98.0, z=11.0)
    v = cg.Guest.__new__(cg.Guest)
    v.g, v.master, v.gid, v.nent = g, MASTER, GUEST, NENT
    v.shots, v.hits, v.retire = {}, [], []
    v.vs_rec, v.vs_pending = {}, {}                  # (as Guest.__init__)
    quiet(v.versus_hits, HOST)
    move(g, SHOT, 102.0)
    return g, v


saved = cu.FREEZE
cu.FREEZE = True
g, v = versus_case()
quiet(v.versus_hits, HOST)
check(left(g) == 0 and pos(g, SHOT) == pos(g, HOST), "versus crossing: range 0 and the host's x, y, z on it at once")
check(hit(g)[0] == 0, 'versus crossing: the hit waits for the next tick')
move(g, HOST, 99.5)
quiet(v.versus_hits, HOST)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', HOST, 0, SHOT) and pos(g, SHOT) == pos(g, HOST),
      "versus: the hit handed, the host's place on it again")
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus taken: not retired in the tick that reads G_HIT 0')
early = True
for k in range(8):
    later(TICK)
    quiet(v.versus_hits, HOST)
    early = early and left(g) == 0
check(early and list(v.vs_pending) == [SHOT], 'versus taken: not retired a tick later, nor before 0.15 s')
later(cu.RETIRE_WAIT - 8 * TICK - 0.001)
quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus taken: not retired just under 0.15 s')
later(0.001 + 1e-6)
quiet(v.versus_hits, HOST)
check(left(g) == -1 and v.vs_pending == {} and v.vs_rec == {}, 'versus taken: retired (range -1) once 0.15 s passed')

g, v = versus_case()
quiet(v.versus_hits, HOST)
shot(g, 101.0, rec=OTHER, left=50, z=11.0)            # reused before the hand
n = len(g.writes)
quiet(v.versus_hits, HOST)
check(hit(g)[0] == 0 and len(g.writes) == n, 'versus reused before the hand: no hit, nothing written')

g, v = versus_case()
quiet(v.versus_hits, HOST)
quiet(v.versus_hits, HOST)                            # handed
shot(g, 101.0, rec=OTHER, left=50, z=11.0)
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)
quiet(v.versus_hits, HOST)
check(left(g, OTHER) == 50, 'versus reused before the retire: the new record not touched')

g, v = versus_case()
quiet(v.versus_hits, HOST)
quiet(v.versus_hits, HOST)                            # handed
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)                            # taken: the retire RETIRE_WAIT later
later(0.1)
quiet(v.versus_hits, HOST)
shot(g, 101.0, rec=OTHER, left=50, z=11.0)            # the slot now another shot, during the wait
later(0.1)
quiet(v.versus_hits, HOST)
check(left(g, OTHER) == 50 and left(g, REC) == 0 and v.vs_pending == {},
      'versus reused during the wait: neither record touched once it is over, retire dropped')

g, v = versus_case()
quiet(v.versus_hits, HOST)
quiet(v.versus_hits, HOST)
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)
later(0.05)
quiet(v.versus_hits, HOST)
shot(g, 95.0, rec=REC, shooter=GUEST, left=100, z=11.0)
later(0.12)
quiet(v.versus_hits, HOST)
check(left(g) == 100 and v.vs_pending == {}, 'versus same slot and record reused during the wait: new shot keeps its range')

cu._said.clear()
g, v = versus_case()                                  # ground first, explosive: the old retire of a spent shot
kind(g, 3)
ended(g)
p0 = pos(g, SHOT)
out = said(v.versus_hits, HOST)
check(pos(g, SHOT) == p0 and v.hits == [], 'versus ground first, explosive: not moved, no hit')
check('versus: hit after the ground (explosive, skipped)' in out, 'versus ground first, explosive: logged')
check(v.vs_rec.get(SHOT) == (REC, GUEST, False, False), 'versus spent shot: its record in the one shape (4 values)')
quiet(v.versus_hits, HOST)
check(hit(g)[0] == 0 and left(g) == -1, 'versus ground first, explosive: retired as a spent shot at once, no hit')

g, v = versus_case()                                  # ground first, direct: its hit handed unfrozen
kind(g, 0)
ended(g)
p0 = pos(g, SHOT)
quiet(v.versus_hits, HOST)
check(pos(g, SHOT) == p0 and v.hits == [SHOT] and hit(g)[0] == 0, 'versus ground first, direct: not frozen, queued')
quiet(v.versus_hits, HOST)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', HOST, 0, SHOT) and pos(g, SHOT) == p0,
      'versus ground first, direct: the hit handed, his shot not moved')
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus ground first, direct: not retired in the tick that reads G_HIT 0')
later(TICK)
quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus ground first, direct: not retired a tick later')
later(cu.RETIRE_WAIT)
quiet(v.versus_hits, HOST)
check(left(g) == -1 and hit(g)[0] == 0, 'versus ground first, direct: retired once 0.15 s passed, no second hit')

AUTO[0] = False


def vs_taken():
    g, v = versus_case()
    quiet(v.versus_hits, HOST)
    quiet(v.versus_hits, HOST)
    g.write(cg.G_HIT, b'\x00')
    quiet(v.versus_hits, HOST)
    return g, v


g, v = vs_taken()
later(0.5)
quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus frames: not retired with the game clock still, 0.5 s on')
frame()
quiet(v.versus_hits, HOST)
check(left(g) == 0 and list(v.vs_pending) == [SHOT], 'versus frames: not retired after one game clock change')
frame()
quiet(v.versus_hits, HOST)
check(left(g) == -1 and v.vs_pending == {}, 'versus frames: retired after two game clock changes (and 0.15 s)')

g, v = vs_taken()
still = True
for k in range(300):
    later(TICK)
    quiet(v.versus_hits, HOST)
    still = still and left(g) == 0
check(still and list(v.vs_pending) == [SHOT], 'versus paused game (clock still): never retired')

g, v = vs_taken()
for k in range(2):
    frame()
    later(0.02)
    quiet(v.versus_hits, HOST)
check(left(g) == 0, 'versus floor: two frames but under 0.15 s: not retired yet')
later(0.2)
quiet(v.versus_hits, HOST)
check(left(g) == -1, 'versus floor: retired once 0.15 s passed too')

for busy in (True, False):
    g, v = vs_taken()
    if busy:
        g.write(cg.G_HIT, b'\x01')
    later(0.05)
    shot(g, 98.0, rec=REC, shooter=GUEST, left=100, z=11.0)   # his next shot: same slot and record
    quiet(v.versus_hits, HOST)
    move(g, SHOT, 102.0)
    later(0.05)
    quiet(v.versus_hits, HOST)                        # it crosses: frozen, in self.hits
    frame()
    later(0.1)
    quiet(v.versus_hits, HOST)                        # (not busy: handed here, in self.retire)
    where = 'queued' if busy else 'handed'
    check(left(g) == 0 and pos(g, SHOT) == pos(g, HOST) and (v.hits if busy else v.retire) == [SHOT],
          'versus next shot in the same slot and record: tracked while the old waits, frozen and %s' % where)
    frame()
    later(0.1)
    quiet(v.versus_hits, HOST)                        # the old shot's wait is over
    check(left(g) == 0 and v.vs_pending == {} and v.vs_rec.get(SHOT, (0,))[0] == REC,
          'versus next shot %s: not retired by the old shot\'s wait' % where)
    if busy:
        g.write(cg.G_HIT, b'\x00')
        quiet(v.versus_hits, HOST)
        check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', HOST, 0, SHOT) and v.retire == [SHOT],
              'versus next shot queued: its hit handed after')
AUTO[0] = True

cu.FREEZE = False
g, v = versus_case()
p0 = pos(g, SHOT)
quiet(v.versus_hits, HOST)
check(left(g) == 100 and pos(g, SHOT) == p0, 'versus freeze off: crossing writes nothing')
quiet(v.versus_hits, HOST)
check(hit(g)[:8] == b'\x01\x00' + struct.pack('<HHH', HOST, 0, SHOT) and pos(g, SHOT) == p0,
      'versus freeze off: the hit handed, his shot not moved')
g.write(cg.G_HIT, b'\x00')
quiet(v.versus_hits, HOST)
check(left(g) == -1, 'versus freeze off: retired (range -1)')
shot(g, 98.0, rec=OTHER, left=60, z=11.0)              # a new shot in that slot: done stays done (as before)
quiet(v.versus_hits, HOST)
move(g, SHOT, 102.0)
quiet(v.versus_hits, HOST)
check(left(g, OTHER) == 60 and v.hits == [] and pos(g, SHOT) != pos(g, HOST),
      'versus freeze off: a done slot stays done (as before)')
cu.FREEZE = saved

check(cu.FREEZE == (os.environ.get('TN_COOP_HIT_FREEZE') != '0'), 'TN_COOP_HIT_FREEZE: on unless 0')
saved = os.environ.get('TN_COOP_HIT_RETIRE_MS')
os.environ.pop('TN_COOP_HIT_RETIRE_MS', None)
w0 = cu._retire_wait()
os.environ['TN_COOP_HIT_RETIRE_MS'] = '40'
w1 = cu._retire_wait()
os.environ['TN_COOP_HIT_RETIRE_MS'] = 'soon'
w2 = cu._retire_wait()
if saved is None:
    os.environ.pop('TN_COOP_HIT_RETIRE_MS', None)
else:
    os.environ['TN_COOP_HIT_RETIRE_MS'] = saved
check(w0 == 0.15 and abs(w1 - 0.04) < 1e-12 and w2 == 0.15, 'TN_COOP_HIT_RETIRE_MS: 150 ms unless set (a bad value: 150)')
check(cu.RETIRE_WAIT == (0.15 if saved is None else cu._retire_wait()), 'RETIRE_WAIT: as the environment says')
print('FAILS: %d' % fails if fails else 'ALL OK')
sys.exit(1 if fails else 0)
