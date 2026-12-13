# Co-op: the guest's suit seen by the mission's zones (English exe, read 02/12/2026).
# A mission's script hears of a group coming into a zone or leaving it (event 110; mission 30: "That's the ship, team"
# when a squad group enters the pickup zone 31). The game's zone test (0x253814, at the start of each AI pass) takes a
# group's place from its record (0x3804F0 + 0x170 g: +0x12 x, +0x14 y, whole units), the player's own group excepted
# (his entity's place). The game keeps that place on its members in the group's update (0x2563D0 -> 0x2571D8: the
# first member's place, or their average) only while the group stands (its state, byte +0x37, under 2); in its other
# states (2, 4) the group is left to its brains, and TN+ coop's code skips the brain of the suit the guest drives (its
# AI hook, 0x249EFC). His group's place then stays behind wherever he goes: measured in mission 30 (02/12/2026, the
# guest walking to the pickup), state 4 for a minute, the place up to 22 units off his suit; in step 1 it was stuck on
# the host's place while the guest stood alone in zone 31, no line (2 runs in 5). So while he drives a suit that is
# alone in its group, its place is kept on his suit here each tick, as 0x2571D8 keeps a standing group's (the same
# whole units). Nothing else of the group is written; a group he shares with others is left to the game (keep_apart,
# coop_squad.py, soon gives him one of his own). TN_COOP_ZONES=0: not done (as before).
# 12/12/2026 (a session where the host's game lagged while the guest walked): only the whole units were written, and
# the game keeps the place in two forms, +0x16 / +0x1A in 16.16 and +0x12 / +0x14 taken from them (0x2571D8 for a
# standing group: the member's +0x0F / +0x13 into +0x16 / +0x1A, then sar 16 into the words; read in the dump). While
# his group walked a path (state 2, 0x2570E3) the game stepped the place on from its stale 16.16 copy and the bridge
# put the words back each tick: 90 state changes in 3 minutes of mission 38, up to 8 a second, each new destination a
# new route for the game to find. Now the place is written whole, both forms, as 0x2571D8 would (unproven to cure the
# lag: the host's pictures a second are now logged, coop_perf.py). TN_COOP_ZONES_FINE=0: the whole units only, as
# before. The state changes are summed in one line every 10 s instead of one line each.
# 12/12/2026 (enemies "stuck" in mission 38): the guest's brain square. TN+ coop's AI hook skips AISoldierThink
# (0x24DF10) for his suit, and with it 0x24D5B8, the only code that copies a soldier's place into its brain (+0x0E /
# +0x10: the entity's x and y >> 16, each frame, for every soldier and the player alike). His stayed where he took the
# suit. Enemies aim their AI at their target's brain square, not at the entity (0x24FD3C: the route to a firing place
# toward it, once a second; 0x250CE0: the distances for the weapon's choice): those fighting him went for spots that
# see where he took the suit. Each tick while he drives a suit, his brain's square is written as 0x24D5B8 would, when
# it differs (only if that brain is his suit's: its entity at +0x0B). Unproven in a game (read from the code).
# TN_COOP_BRAIN_SQUARE=0: not.
import os, struct, time
from game_addr import ga

GROUPS, GROUP_N, BRAINS, BRAIN_N, AI_MAX = ga(0x3804F0), 0x170, ga(0x3832F0), 0x14E, 0x3C
G_USED, G_COUNT, G_PLACE, G_FINE, G_STATE = 0x00, 0x10, 0x12, 0x16, 0x37
ON = os.environ.get('TN_COOP_ZONES') != '0'
B_SQUARE, B_ENT = 0x0E, 0x0B              # a brain's map square (2 words), its entity (word)
SQUARE = os.environ.get('TN_COOP_BRAIN_SQUARE') != '0'
FINE = os.environ.get('TN_COOP_ZONES_FINE') != '0'
# the 16.16 place written only when its whole units differ, when it is more than 0.05 unit off, or once when the group
# starts a path (state 2 and up: the game steers from the fraction): an exact compare wrote it at almost every step (600
# in 10 s walking, 250 standing), in state 0 / 1 mostly for nothing (the game copies the suit's place itself).
# TN_COOP_ZONES_TOL=0: the exact compare.
TOL = os.environ.get('TN_COOP_ZONES_TOL') != '0'
TOL_FINE = 0x0CCC                         # 0.05 unit in 16.16
DRIFT_GAP = 0.25                          # (s) a drift write at most this often: a path the game steps away from
                                          # his suit is not pulled back every frame (the 12/12 tug of war)
SUM_EVERY = 10.0


class ZonePlace:
    def __init__(self, guest, log=print):
        self.guest, self.log = guest, log
        self.on = ON
        self.said = None                  # (suit, group, its state) last told
        self.stale = False                # the group's place was off his suit by more than a unit (told once a time)
        self.writes = 0
        self.drifts = self.sum_d = 0      # writes for a drift alone (in the summary)
        self.drift_t = 0.0
        self.fine = FINE
        self.flips = 0                    # state changes of his group since the last summary
        self.sum_t, self.sum_w = time.time(), 0
        self.square = SQUARE
        self.sq_writes = self.sq_w = 0    # his brain's square written (all, at the last summary)
        self.sq_said = None

    def tick(self):
        """each tick while he drives a suit (coop_guest.py step, state OK)"""
        gu = self.guest
        if not gu.gid:
            return
        g = gu.g
        b = g.read(gu.master + 0x25 * gu.gid + 0x21, 1)[0]     # his suit's brain
        if not 0 < b < AI_MAX:
            return
        ba = BRAINS + BRAIN_N * b
        if self.square:
            br = g.read(ba + B_ENT, 7)                         # (+0x0B entity, +0x0E / +0x10 its square)
            if struct.unpack_from('<H', br)[0] == gu.gid:
                fx, fy = struct.unpack('<2i', g.read(gu.master + 0x25 * gu.gid + 0x0F, 8))
                sq = struct.unpack_from('<2h', br, 3)
                if sq != (fx >> 16, fy >> 16):
                    g.write(ba + B_SQUARE, struct.pack('<2h', fx >> 16, fy >> 16))
                    self.sq_writes += 1
                    if self.sq_said != (gu.gid, b):
                        self.sq_said = (gu.gid, b)
                        self.log('coop zones: suit %d\'s brain %d square (%d, %d) kept on the suit (%d, %d)' % (
                            gu.gid, b, sq[0], sq[1], fx >> 16, fy >> 16))
        grp = g.read(ba + 6, 1)[0]
        if not 0 < grp < 32:
            return
        a = GROUPS + GROUP_N * grp
        r = g.read(a, G_STATE + 1)
        if not r[G_USED]:
            return
        fx, fy = struct.unpack('<2i', g.read(gu.master + 0x25 * gu.gid + 0x0F, 8))
        x, y = fx >> 16, fy >> 16
        place = struct.unpack_from('<2h', r, G_PLACE)
        fine = struct.unpack_from('<2i', r, G_FINE)
        alone = r[G_COUNT] == 1
        key = (gu.gid, grp, r[G_STATE], alone)
        moved = self.said is not None and key != self.said and r[G_STATE] >= 2   # (any change of key in state 2 and up, a path started or not: written once, whatever the drift)
        if key != self.said:
            first = self.said is None or self.said[:2] != key[:2] or self.said[3] != alone
            if not first:
                self.flips += 1
            self.said = key
            if first:                     # (a new suit or group: told at once; its state changes summed below)
                self.log('coop zones: suit %d in AI group %d (state %d, %d brain%s), its place (%d, %d), the suit at (%d, %d)%s' % (
                    gu.gid, grp, r[G_STATE], r[G_COUNT], '' if alone else 's', place[0], place[1], x, y,
                    '' if self.on else ' [kept by the game only: TN_COOP_ZONES=0]'))
        off = abs(place[0] - x) > 1 or abs(place[1] - y) > 1
        if off and not self.stale:
            self.log('coop zones: group %d\'s place (%d, %d) is off the guest\'s suit (%d, %d), group state %d%s' % (
                grp, place[0], place[1], x, y, r[G_STATE], ': kept on his suit' if self.on and alone else ''))
        self.stale = off
        if self.on and alone:
            if self.fine and TOL:
                drift = max(abs(fine[0] - fx), abs(fine[1] - fy)) > TOL_FINE
                need = place != (x, y) or moved
                if not need and drift and time.time() - self.drift_t >= DRIFT_GAP:   # (any state: never far off
                    need = True                                                        # when the game takes a path)
                    self.drifts += 1
                    self.drift_t = time.time()
            else:
                need = place != (x, y) or fine != (fx, fy)
            if self.fine and need:
                g.write(a + G_PLACE, struct.pack('<2h2i', x, y, fx, fy))   # (+0x12 .. +0x1D in one write)
                self.writes += 1
            elif not self.fine and place != (x, y):
                g.write(a + G_PLACE, struct.pack('<2h', x, y))
                self.writes += 1
        now = time.time()
        if now - self.sum_t >= SUM_EVERY:
            if self.flips or self.sq_writes != self.sq_w or self.writes != self.sum_w:
                self.log('coop zones: group %d: %d state changes, %d place writes (%d for a drift), %d brain square writes '
                         'in %.0f s (now state %d)%s' % (
                    grp, self.flips, self.writes - self.sum_w, self.drifts - self.sum_d, self.sq_writes - self.sq_w,
                    now - self.sum_t, r[G_STATE], '' if self.fine else ' [whole units only: TN_COOP_ZONES_FINE=0]'))
            self.flips, self.sum_t, self.sum_w, self.sq_w, self.sum_d = 0, now, self.writes, self.sq_writes, self.drifts
