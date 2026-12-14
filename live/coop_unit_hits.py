# The co-op guest's shots on the unit he aims at. The TN+ Coop cave fires his weapon through the game's own fire
# (0x28A878) with no target entity (it pushes 0): measured on 2026-11-18 (Aegis, fusion rifle), his bolts then fly
# through the enemy under his crosshair (0.05-0.4 units from its middle) and on to their range, and its armour never
# drops, in every aim mode. The player's own shots carry the unit under his click (0x269F28 -> 0x262D4C), the AI's its
# target. So, as versus mode does for the host (coop_guest.versus_hits): the unit his shot was aimed at (his window's
# pick, the bridge's cast, his lock) is remembered with each of his projectiles, and when one crosses that unit's body
# where it is NOW on the host, the game is handed the hit (G_HIT mailbox: the game's damage queue, 0x2D64E8: damage by
# weapon, side, shield, armour, death) and the projectile is retired, as a hit ends it. Only that unit: like the
# game's own shots, his pass through the others. TN_COOP_UNIT_HITS=0: off (the shots as before).
# The hit is frozen as the game's own impact (14/12/2026, rig QA: his missiles did 5-8 % more than the host's, 1849
# and 1900 against 1751): the game ends the host's missile by copying its target's place onto it (MASTER[target]+0xF
# onto MASTER[proj]+0xF) and its range to 0, so its blast is at the target's middle (d = 0) and it never moves again
# (the game's moves return at range 0). His went on flying until the retire (range -1) a bridge tick later: met the
# ground meanwhile, the game's ground contact made a second blast behind the unit. Now, as soon as his shot crosses the
# unit: range 0 and the unit's x, y, z on it (the game's copy is 18 bytes: the 6 after x, y, z are the heading +0x1B,
# pitch +0x1D and +0x1F, not copied: the blast does not use them and his shot keeps its own facing on screen); the
# unit's place again when the hit is handed (it has moved since). A shot of his already spent (range 0 or less), or a
# slot taken by another entity or record, is neither frozen, nor handed, nor retired. TN_COOP_HIT_FREEZE=0: as before.
# A crossing is seen only after the shot passed the unit: met the ground in that same bridge tick, the game set its range
# to 0 already (its ground hit; an explosive one's blast spawned). A direct weapon (blast type, W_TABLE[its type] + 7,
# 0) still gets its hit, unfrozen, as before the freeze; an explosive one none (another hit would be a second blast).
# Its type: its entity's byte +2 (the weapon type, as coop_world_sound reads it; +0x18 of its record is the top half of
# the range left, an i32 at +0x16).
# The retire (range -1) of a handed shot waits (same gate): the game's blast for that hit spawns at the end of its frame
# and needs the shot still a live projectile, and the bridge may read G_HIT back at 0 in that same frame, before the end;
# range -1 makes the game's next move put it away (a range-0 record lingers until freed). A bridge tick later is not
# enough (the bridge loops ~60 times a second, the DOS game makes 15-30 frames: often the same game frame), and a time
# alone is not either (the game is CPU-bound under DOSBox: under ~13 frames a second in a busy mission, 0.15 s is less
# than 2 frames). So the wait is in the game's frames: the game's clock (CLOCK, ms, advances once per mission frame) as
# read in the tick that first read G_HIT back at 0, then the shot is retired only once that clock has changed at least
# twice on later ticks (two frame boundaries: the take's frame is over and its blast out), AND RETIRE_WAIT (0.15 s,
# TN_COOP_HIT_RETIRE_MS) has passed since that tick: kept as a floor, it is the timing tested on the rig at normal frame
# rates, and a clock read gone wrong (a value that keeps changing) cannot retire before it. A paused game (the clock
# still) never retires the shot: harmless (it is frozen at range 0). Its slot and record are checked again then, and
# it is not retired when that slot and record are queued or handed again (his NEXT shot, given them by the game and
# frozen there: the -1 would end it before its hit is handed). clock: the time it is measured on (a test sets its own).
# A crossing already seen marks the slot 'done' with its record; with the freeze on, a new shot in that slot (another
# record, or the same record with its range back above 0: a frozen, spent or retired shot has 0 or less) is tracked.
# The knockback (14/12/2026): after every unit-contact HIT the game pushes the target's body (0x2D9892 / FR 0x2D99E2:
# k = 8 x W_TABLE[type] byte +0x20, type the i16 at +0x1A of the projectile's record; X = vx * k, Y = vy * k,
# Z = vz * k / 4 rounded toward 0, 32-bit products, v the record's i32 +0xA, +0xE, +0x12; then 0x2F0CA5 / FR 0x2F0E95
# with the body's handle: slot = BODY_SLOT[4 x handle], PHYS + 0xA0 x slot +0x38, +0x3C, +0x40 += X, Y, Z, at
# 0x313B30 / FR 0x313DB0). The cave only calls HIT: his hits never pushed. So the same push, once per handed hit, when
# G_HIT is written (push): units and suits only (class 1, 2), a body (handle not 0, slot under 0x60). The freeze does
# not touch v (range and place only), nor do the game's moves at range 0. TN_COOP_HIT_PUSH=0: off.
import os, struct, time
from coop_aim import UNIT_BODY
from game_addr import ga

ON = os.environ.get('TN_COOP_UNIT_HITS') != '0'
FREEZE = os.environ.get('TN_COOP_HIT_FREEZE') != '0'
PUSH = os.environ.get('TN_COOP_HIT_PUSH') != '0'
BODY, BODY_SLOT, BODY_MAX = 0x22, ga(0x44B9E4), 0x60   # the entity's body handle (byte); its slot (i32 per handle)
PHYS, PHYS_N, PHYS_V = ga(0x44F2EC), 0xA0, 0x38       # the bodies: +0x38, +0x3C, +0x40 the push the game adds to
V, W_TYPE, W_PUSH = 0x0A, 0x1A, 0x20                  # record: v (3 i32), its weapon type (i16); W_TABLE: push byte
G_HIT = 0x46C200                  # (coop_guest.py) 1 = a hit to take, +2 the entity hit, +6 the projectile
PROJ, PROJ_N = ga(0x39BDF0), 0x1E      # projectile records: +6 the shooter, +0x16 range left
LEFT = 0x16
W_TABLE, W_N = ga(0x395110), 0x24  # weapon table: +7 the blast type (0: a direct weapon)
CLOCK = ga(0x446AE8)               # the game's clock (u32, ms): advances once per mission frame (coop_guest.py)
FRESH = 0.4                        # a projectile of his that appears this long after his fire is that shot's (s)
SLACK = 0.05                       # (the body a little wider than the cast's: the projectile's steps are long)


def _retire_wait():
    try:
        w = float(os.environ.get('TN_COOP_HIT_RETIRE_MS', '150')) / 1000.0
    except ValueError:
        return 0.15
    return w if 0.0 <= w <= 2.0 else 0.15             # (nan, inf or past 2 s: the default)


RETIRE_WAIT = _retire_wait()       # a handed shot retired this long after the game took its hit, not before (s)
clock = time.monotonic             # (the retire's clock: a test puts its own here)


def game_clock(g):
    """the game's clock (ms; changes once per mission frame)"""
    return struct.unpack('<I', g.read(CLOCK, 4))[0]


def waited(w, now, c):
    """w: [the take's tick (clock()), the game clock last seen, its changes since], updated with c, the game clock
    of this tick: True once the game clock changed at least twice since the take (two frame boundaries) and
    RETIRE_WAIT passed (call it once per tick)"""
    if c != w[1]:
        w[1], w[2] = c, w[2] + 1
    return w[2] >= 2 and now - w[0] >= RETIRE_WAIT


def done(s):
    """a shot's tracking says 'done' (hit or spent): ('done', its record)"""
    return s is not None and s[0] == 'done'


def crosses(a, b, c, r, lo, hi):
    """the step a -> b passes through the upright cylinder at c (radius r, from c.z + lo to c.z + hi)"""
    dx, dy = b[0] - a[0], b[1] - a[1]
    n = dx * dx + dy * dy
    t = 0.0 if n < 1e-9 else max(0.0, min(1.0, ((c[0] - a[0]) * dx + (c[1] - a[1]) * dy) / n))
    x, y, z = (u + (v - u) * t for u, v in zip(a, b))
    return (x - c[0]) ** 2 + (y - c[1]) ** 2 < (r + SLACK) ** 2 and c[2] + lo - SLACK < z < c[2] + hi + SLACK


def his_shot(g, M, i, gid, rec=None):
    """entity i is still a live projectile (class 5) shot by suit gid, in record rec if given: its record, else None"""
    b = g.read(M + 0x25 * i, 5)
    if not (gid and b[0] and b[1] == 5):
        return None
    r = struct.unpack_from('<h', b, 3)[0]
    if rec is not None and r != rec:
        return None
    if struct.unpack('<h', g.read(PROJ + PROJ_N * r + 6, 2))[0] != gid:
        return None
    return r


def left(g, rec):
    """a projectile record's range left"""
    return struct.unpack('<i', g.read(PROJ + PROJ_N * rec + LEFT, 4))[0]


def freeze(g, M, i, rec, e):
    """his shot i (record rec) ended on entity e as the game ends the host's missile: range 0 first (the game moves it
    no more), then e's x, y, z on it (its blast at e's middle)"""
    g.write(PROJ + PROJ_N * rec + LEFT, struct.pack('<i', 0))
    g.write(M + 0x25 * i + 0x0F, g.read(M + 0x25 * e + 0x0F, 12))


def explosive(g, M, i):
    """projectile i has a blast: its type's W_TABLE line (its entity's byte +2) has a blast type (+7) not 0"""
    return g.read(W_TABLE + W_N * g.read(M + 0x25 * i + 2, 1)[0] + 7, 1)[0] != 0


after_ground = {'direct, handed': 0, 'explosive, skipped': 0}
_said = {}


def after_the_ground(g, M, i, who='guest'):
    """a crossing seen on a shot of his the ground already ended (range 0): True to hand its hit (direct weapon, no
    freeze), False to skip it (explosive: its ground blast happened); counted, the line at most every 2 s per case"""
    case = 'explosive, skipped' if explosive(g, M, i) else 'direct, handed'
    after_ground[case] += 1
    now = time.monotonic()
    if now - _said.get(case, -1e9) >= 2.0:
        _said[case] = now
        print('%s: hit after the ground (%s) (so far: %d direct handed, %d explosive skipped)'
              % (who, case, after_ground['direct, handed'], after_ground['explosive, skipped']), flush=True)
    return case == 'direct, handed'


def _i32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def knock(v, k):
    """the game's push for velocity v (3 i32) and k (8 x the weapon's push byte): X, Y, Z as its code (32-bit products,
    Z / 4 rounded toward 0)"""
    z = _i32(v[2] * k)
    return _i32(v[0] * k), _i32(v[1] * k), (z + 3 if z < 0 else z) >> 2


pushes = 0
_pushed = [-1e9]


def push(g, M, e, rec, who='guest'):
    """the game's knockback for the hit of record rec on entity e (call it once, when the hit is handed): its body's
    push += X, Y, Z. The X, Y, Z added, or None (off, not a unit or suit, no body, or a push of 0)"""
    global pushes
    if not PUSH:
        return None
    b = g.read(M + 0x25 * e, BODY + 1)
    if b[1] not in (1, 2) or b[BODY] == 0:
        return None
    slot = struct.unpack('<i', g.read(BODY_SLOT + 4 * b[BODY], 4))[0]
    if not 0 <= slot < BODY_MAX:
        return None
    r = g.read(PROJ + PROJ_N * rec, PROJ_N)
    t = struct.unpack_from('<h', r, W_TYPE)[0]
    if not 0 <= t < 0x100:
        return None
    k = 8 * g.read(W_TABLE + W_N * t + W_PUSH, 1)[0]
    xyz = knock(struct.unpack_from('<3i', r, V), k)
    if not any(xyz):
        return None
    a = PHYS + PHYS_N * slot + PHYS_V
    old = struct.unpack('<3i', g.read(a, 12))
    g.write(a, struct.pack('<3i', *(_i32(o + d) for o, d in zip(old, xyz))))
    pushes += 1
    now = time.monotonic()
    if now - _pushed[0] >= 2.0:
        _pushed[0] = now
        print('%s: push on %d (%d, %d, %d) (%d so far)' % (who, e, xyz[0], xyz[1], xyz[2], pushes), flush=True)
    return xyz


def place(g, M, i, e):
    """e's x, y, z on the frozen shot i again (when the hit is handed: e has moved since)"""
    g.write(M + 0x25 * i + 0x0F, g.read(M + 0x25 * e + 0x0F, 12))


class UnitHits:
    def __init__(self, guest):
        self.cg = guest
        self.fired = (0.0, 0)          # (when, the entity his shot was aimed at; 0: none)
        self.shots = {}                # his projectile -> [its target, its last place, its record] (('done', its
        # record): hit or spent)
        self.queue, self.retire = [], []   # queue: (shot, unit, record, shooter, frozen); retire: (shot, record, shooter)
        self.pending = []                  # (shot, record, shooter, [the take's tick, game clock, its changes]): retired
        # once the game clock changed twice and RETIRE_WAIT passed (waited)
        self.n = 0
        self.on = ON
        self.freeze = FREEZE

    def aimed(self, what, game=False):
        """his fire this frame, aimed as the bridge's aim line says ('pick unit N', 'unit N', 'lock N'). game: the
        game has that unit as the shot's target (his lock, TN+ coop6: coop_target.py) and hits it itself, as the
        host's: no hit of ours for that shot"""
        w = what.split()
        ent = int(w[-1]) if not game and len(w) >= 2 and w[-2] in ('unit', 'lock') and w[-1].isdigit() else 0
        self.fired = (time.time(), ent)

    def tick(self):
        if not self.on:
            return
        cg = self.cg
        g, M, gid = cg.g, cg.master, cg.gid
        now = clock()
        gc = game_clock(g) if self.freeze else None
        busy = {(q[0], q[2]) for q in self.queue} | {(r[0], r[1]) for r in self.retire}
        wait = []
        for i, rec, who, w in self.pending:                   # taken two game frames ago: its blast is out by now
            if not waited(w, now, gc):
                wait.append((i, rec, who, w))
            elif (i, rec) in busy:
                pass                                          # his next shot, frozen in that slot and record: not it
            elif his_shot(g, M, i, who, rec) is not None and left(g, rec) == 0:
                # (not another entity's slot or record by now, and still the handed shot: range 0. His next shot,
                # given the same slot and record by the game while this one waited, flies with range > 0)
                g.write(PROJ + PROJ_N * rec + LEFT, struct.pack('<i', -1))
        self.pending = wait
        if g.read(G_HIT, 1)[0] == 0:                          # the game took the last hit: retire it, send the next
            if self.freeze:
                gt = game_clock(g)                            # (the take's clock read after G_HIT: no frame lost)
                self.pending += [(i, rec, who, [now, gt, 0]) for i, rec, who in self.retire]   # (frames from now)
            else:
                for i, rec, who in self.retire:
                    if his_shot(g, M, i, who, rec) is not None:
                        g.write(PROJ + PROJ_N * rec + LEFT, struct.pack('<i', -1))
            self.retire = []
            while self.queue:
                i, e, rec, who, frozen = self.queue.pop(0)
                if his_shot(g, M, i, who, rec) is None or (frozen and left(g, rec) != 0):
                    continue                                  # gone, reused or ended otherwise: no hit
                if frozen:
                    place(g, M, i, e)
                g.write(G_HIT + 2, struct.pack('<HHH', e, 0, i))
                g.write(G_HIT, b'\x01')
                push(g, M, e, rec)                        # (the game's knockback, which the cave's HIT leaves out)
                self.retire.append((i, rec, who))
                self.n += 1
                print('guest: hit on %d (his shot %d)' % (e, i), flush=True)
                break
        if not gid:
            return
        tab = g.read(M, 0x25 * cg.nent)
        now = time.time()
        seen = {}
        for i in range(1, cg.nent):
            b = tab[0x25 * i:0x25 * i + 0x1B]
            if not (b[0] and b[1] == 5):
                continue
            k = struct.unpack_from('<h', b, 3)[0]
            rec = g.read(PROJ + PROJ_N * k, PROJ_N)
            if struct.unpack_from('<h', rec, 6)[0] != gid:
                continue
            p = tuple(v / 65536 for v in struct.unpack_from('<3i', b, 0x0F))
            s = self.shots.get(i)
            if self.freeze and s is not None and (s[-1] != k or (done(s) and struct.unpack_from('<i', rec, LEFT)[0] > 0)):
                s = None                                      # a new shot of his in that slot (another record, or the
                # same one flying again: a frozen, spent or retired shot has range 0 or less)
            if s is None:                                     # new: the shot of his last fire, if recent
                s = [self.fired[1] if now - self.fired[0] < FRESH else 0, p, k]
            if done(s) or not s[0]:
                seen[i] = s
                continue
            e = s[0]
            u = tab[0x25 * e:0x25 * e + 0x1B]
            if u[0] and u[1] in UNIT_BODY:
                r, lo, hi = UNIT_BODY[u[1]]
                c = tuple(v / 65536 for v in struct.unpack_from('<3i', u, 0x0F))
                if crosses(s[1], p, c, r, lo, hi):
                    seen[i] = ('done', k)
                    k = his_shot(g, M, i, gid)
                    if k is None or left(g, k) < 0:            # gone, reused, or retired already: no hit
                        continue
                    if left(g, k) == 0:                       # the ground ended it in the same tick
                        if self.freeze and after_the_ground(g, M, i):
                            self.queue.append((i, e, k, gid, False))
                        continue                              # (freeze off: as d90db8e, no hit)
                    if self.freeze:
                        freeze(g, M, i, k, e)
                    self.queue.append((i, e, k, gid, self.freeze))
                    continue
            s[1] = p
            seen[i] = s
        self.shots = seen
