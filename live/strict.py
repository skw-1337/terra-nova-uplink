# Strict orders (on unless TN_STRICT_ORDERS=0): the squad keeps the player's last order until he gives another.
#
# What the game does (English exe; the same code in the French one, the addresses from orders.py's signatures). A
# squad is an AI group (0x170 bytes: +0xCB its state, +0xCC the state kept aside, +0xA9 the entity it follows, +0x90
# a leg of its way is out, +0x91 where that leg ends, +0x95 its path record, +0xDA the point it holds, +0x12 where
# the group is), and an order only sets that state: follow me / formation 8 (following the player), stay at
# location 4, go to nav point 1 or 5 with a destination. The group then changes it by itself: messages of its
# handler (0x254871) turn "stay" and "formation" into state 1, free to attack; and "go to nav point" is taken in
# one of two ways, by what +0x90 says at that instant:
# - no leg out (a squad at rest): state 1, the whole path at once. It gets there (mission 30, 24 units: 27 and 37 s;
#   mission 21, 30 units: 30 s), but in state 1 the squad is free to attack: under fire it may go after the enemy
#   instead (4 of 6 arrived, four enemy soldiers at contact).
# - a leg out (a squad on the move: following, walking back...): state 5, one stretch of the way, then the state
#   kept aside or 1: the squad left standing some 20 units short, or brought back to the player.
#
# So the bridge remembers what the player last told each squadmate (the wheel's orders as it sends them, his own COMM
# keys read from the game's order block) and, ten times a second, sees to it:
# - follow me, assume formation: the group put back in state 8, following the player.
# - hold position: the group put back in state 4, its held point where the squadmates stand when the order comes
#   (their middle). Not the game's own point for it: a group that walked to a point of ours still "is", for the
#   game, where it set off, and its "stay at location" sent the squad back there (seen 30/11/2026).
# - move there: the point he showed, and they stay there. A group in state 4 that has a leg out walks on, leg after
#   leg, to the point it holds, fights on the way and stays (mission 21, 30 units, the squad then 0.6 to 1.5 units
#   from the point: still gathering on the player 24 s, sent back while walking home 5 to 8 s, four enemy soldiers
#   at contact 22 to 24 s); one with no leg out asks for no way at all (mission 30: 60 s without a step). So:
#   . a squad on the move (a leg out in a group it is for): the wheel's "move there" reaches the game as "hold
#     position" (its keys: the squadmates answer, their groups are split or joined as for any order) and the
#     point is written;
#   . a squad at rest: the game's own "go to nav point", nothing written while it walks; a squad that stands still
#     short of the point 4 seconds is given it again (twice at most); once half of them are within 3.5 units the
#     point is held. Taken in state 5 after all (a leg came out meanwhile): held as a point at once.
#   Never the state written over a "go to nav point" taken in state 1: the squad walks its path there and some
#   way back, then stands for good, deaf to "follow me" (seen 30/11/2026, three sessions).
#   A group holding a point with squadmates left standing far from it (a leg still out when the point changed
#   can stay out for good) is told "follow me" for a moment (written, nothing typed), which sets them walking
#   again, then the point; twice an order at most.
# - attack my target: the game's own way (state 1, a task "attack that group") while the target lives; once it is down
#   the order kept before it comes back (the squad returns to the player, to its point...). A target with no AI of its
#   own (a building, locked with the game's keys: the wheel takes none) cannot be told dead from alive here: that
#   attack is the game's own way to the end, and nothing comes back after it.
# Take cover and retreat are left as the game carries them out (they end the order kept before).
# No order is typed for a squadmate who lags or wanders (the rule of 29/11: "his order again after 10 seconds far"):
# the squad sets off one after the other, the last one 10 seconds and more after the order, and an order that reaches
# a squadmate while the game works out his way leaves him standing for good (seen 30/11/2026, and in co-op).
# The squadmates aim, shoot and dodge by themselves throughout: only where they go is held. Nothing is written in a
# group that is not on the player's side, nor outside a mission, nor while the game is paused or in a menu. In co-op
# the squadmate the guest plays is left out: no order is kept for him.
import math
import struct
import time

from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM

STAY, FORMATION = 4, 8
QUIET = 1.5                        # seconds after an order in which nothing is written (the game takes it in)
AFTER = 3.0                        # ... and in which the bridge types no order of its own
ARRIVE = 3.5                       # units from the point: arrived
AGAIN = 2                          # "go to nav point" is typed again that many times at most for one order
FAR = 6.0                          # units from the point held: not there yet
STAND_S, FIRST_S = 8.0, 12.0       # standing that long while FAR, the order that old: left behind (see tick)
KICK_S, KICKS, KICK_GAP = 2.5, 2, 15.0   # ... then "follow me" for that long, that many times an order, that far apart
NAMES = {HOLD: 'the point held', FOLLOW: 'follow me'}


class Strict:
    def __init__(self, o, log=print, human=lambda: 0, quiet=QUIET):
        self.o, self.log = o, log
        self.human = human         # the squadmate a person plays (co-op's guest; 0: none): his entity, never held
        self.want = {}             # squadmate's entity -> the order kept (follow: [FOLLOW, ..]; a point: see _point)
        self.block = None          # the game's order block as last seen (16 bytes)
        self.quiet_s = quiet       # nothing is written for that long after an order (0: at once, for the checks)
        self.quiet = 0.0           # when an order was last taken by the game (the wheel's, the player's keys, ours)
        self.told = {}             # group -> (when a write in it was last put in the log, those since)
        self.stand = {}            # squadmate's entity -> (since when he stands, where)
        self.kick = {}             # group -> until when it is told "follow me" to set it going again

    def ready(self):
        o = self.o
        return o.ok and o.groups is not None

    def clear(self):
        self.want.clear()
        self.stand.clear()
        self.kick.clear()
        self.block = None

    @staticmethod
    def _point(pt, now, way=False):
        """a point to walk to and hold: [HOLD, the point, -, when given, the game's own "go to nav point" is on its
        way there (nothing written meanwhile), times set going again by "follow me", when last, times the game's
        order was typed again, when they last moved, where they were then (x, y)]"""
        return [HOLD, (int(pt[0]), int(pt[1])), False, now, way, 0, 0.0, 0, now, -1e9, -1e9]

    def back(self):
        """The game's clock went back: a save was loaded or the mission begun again. The orders kept were given in
        the game that is gone; the one that came has its own (the group's state, as saved)."""
        if self.want:
            self.log('strict orders: the clock of the game went back (a save loaded, the mission begun again), the orders kept are dropped')
        self.clear()

    def _groups(self, who):
        """the records of the groups an order is for (who: 0 the squad, 1-3 squadmate k), the guest's own left out"""
        o = self.o
        n, mates = o.squad()
        hm = self.human()
        out = set()
        for k, e, p in mates:
            if who in (0, k) and e != hm and o.u8(o.master + 0x25 * e):
                b = o.u8(o.master + 0x25 * e + 0x21)
                if b:
                    a = o.groups + 0x170 * o.u8(o.ai + 0x14E * b + 6)
                    if o.u8(a + 7) == 1:
                        out.add(a)
        return out

    def move_keys(self, who):
        """the order to type for the wheel's "move there" (who: 0 the squad, 1-3 squadmate k): "hold position" for
        a squad on the move (a leg out in a group it is for: the point written then makes it walk on to it), the
        game's own "go to nav point" for one at rest (it alone sets a squad at rest walking)"""
        if not self.ready():
            return MOVE
        return HOLD if any(self.o.u8(a + 0x90) == 1 for a in self._groups(who)) else MOVE

    def _set(self, order, who_entity, x, y, now, target=0, way=True):
        """who_entity: 0 every squadmate; target: the entity to attack; way: a "move there" the game took as its own
        "go to nav point" (False: as "hold position", see move_keys)"""
        o = self.o
        n, mates = o.squad()
        hm = self.human()
        here = None                                     # "hold position": the middle of those it is for
        if order == HOLD:
            at = [struct.unpack('<2i', o.g.read(o.master + 0x25 * e + 0xF, 8)) for k, e, p in mates
                  if who_entity in (0, e) and e != hm]
            if at:
                here = (int(round(sum(a[0] for a in at) / 65536.0 / len(at))), int(round(sum(a[1] for a in at) / 65536.0 / len(at))))
        for k, e, p in mates:
            if who_entity in (0, e):
                self.stand.pop(e, None)                 # (standing is counted from the order on)
                if e == hm:                             # (a person: he goes where he likes)
                    self.want.pop(e, None)
                elif order == MOVE:
                    self.want[e] = self._point((x, y), now, way)
                elif order == HOLD and here:
                    self.want[e] = self._point(here, now)
                elif order in (FOLLOW, FORM):
                    self.want[e] = [FOLLOW, None, False, now]
                elif order == ATTACK and target and o.u8(o.master + 0x25 * target + 0x21):
                    was = self.want.get(e)              # the order before it comes back once the target is down
                    if was and was[0] == ATTACK:
                        was = was[4]
                    self.want[e] = [ATTACK, target, False, now, was]
                else:
                    self.want.pop(e, None)

    def given(self, order, who, x=0.0, y=0.0, typed=None, now=None):
        """an order of the wheel the game has just taken (who: 0 the squad, 1-3 squadmate k; typed: the order its
        keys were for, when not the same: "hold position" for a "move there", see move_keys; now: for the checks)"""
        if not self.ready():
            return
        n, mates = self.o.squad()
        e = next((m for k, m, p in mates if k == who), None) if who else 0
        if e is None:
            return
        now = time.time() if now is None else now
        self._typed(now)
        self._set(order, e, x, y, now, struct.unpack_from('<H', self.block, 8)[0] if order == ATTACK else 0,
                  typed in (None, MOVE))

    def _typed(self, now=None):
        """keys of the bridge have just been taken: the game's order block is ours, not the player's"""
        self.block = self.o.g.read(self.o.order, 16)
        self.quiet = time.time() if now is None else now

    def _own_keys(self, now):
        """an order the player gave with the game's own keys: the order block changed and it was not the wheel"""
        o = self.o
        blk = o.g.read(o.order, 16)
        if self.block is not None and blk != self.block:
            code, flags, who, grp, tx, ty, par = struct.unpack_from('<7H', blk)
            order = {0x07: FOLLOW, 0x0D: MOVE, 0x13: ATTACK}.get(code)
            if code == 0x0A:
                order = {4: COVER, 5: RETREAT, 6: FORM, 7: HOLD}.get(par)
            if code:                                    # (0: an order being typed)
                self.quiet = now
                # anything else (aggressive, cautious, hold fire...): the game's own way from here on
                self._set(order if order is not None else COVER, who if flags & 0x0400 else 0, tx, ty, now,
                          tx if order == ATTACK else 0)
        self.block = blk

    def tick(self, now, in_mission, running):
        """in_mission: a mission is being played; running: not in a menu nor paused"""
        if not self.ready():
            return
        if not in_mission:
            if self.want or self.block is not None:
                self.clear()
            return
        o = self.o
        if o.typing or o.busy.locked() or not running:
            return
        self._own_keys(now)
        if not self.want:
            return
        # The game is taking an order in: it puts squadmates in groups of their own, joins them again... Nothing is
        # written meanwhile (a precaution: the game failed once, a second after an order, in a session of 33 orders
        # in three minutes; not known to be these writes' doing, and not seen again on the rig).
        if self.quiet_s and now - self.quiet < self.quiet_s:
            return
        g = o.g
        me = o.u16(o.pid + 2)
        groups = {}                                     # group -> the squadmates of it that were given an order
        hm = self.human()
        for e in list(self.want):
            rec = o.master + 0x25 * e
            b = o.u8(rec + 0x21) if o.u8(rec) else 0
            if not b or e == hm:
                del self.want[e]                        # (gone: dead, evacuated; or a person plays him now)
                continue
            groups.setdefault(o.u8(o.ai + 0x14E * b + 6), []).append(e)
        for gi, ents in groups.items():
            a = o.groups + 0x170 * gi
            if o.u8(a + 7) != 1:                        # (not on the player's side: never touched)
                continue
            w = self.want[ents[0]]
            ents = [e for e in ents if self.want[e][0] == w[0]]      # (a group has one state: the first one's order)
            st, fol = o.u8(a + 0xCB), o.u16(a + 0xA9)
            if w[0] == ATTACK:                          # free to attack until the target is down, then the order before
                t = o.master + 0x25 * w[1]
                if o.u8(t) and o.u8(t + 0x21):
                    continue
                for e in ents:
                    was = self.want[e][4] if self.want[e][0] == ATTACK else None
                    if was:
                        was[3] = now
                        if was[0] == HOLD:              # (a point: counted afresh from here)
                            was[5:11] = [0, 0.0, 0, now, -1e9, -1e9]
                        self.want[e] = was
                    else:
                        del self.want[e]
                self.log('strict orders: the target is down, back to %s' % (NAMES.get(w[4][0], 'the game\'s own way') if w[4] else 'the game\'s own way'))
                continue
            if w[0] == FOLLOW:
                if st != FORMATION or fol != me:
                    g.write(a + 0xA9, struct.pack('<H', me))
                    g.write(a + 0xCB, bytes([FORMATION]))
                    self._trace(now, gi, '"follow me"', st, fol)
            elif w[0] == HOLD:
                pt = w[1]
                ents = [e for e in ents if self.want[e][1] == pt and self.want[e][4] == w[4]]
                at = [tuple(v / 65536.0 for v in struct.unpack('<2i', g.read(o.master + 0x25 * e + 0xF, 8))) for e in ents]
                cx, cy = sum(p[0] for p in at) / len(at), sum(p[1] for p in at) / len(at)
                if w[4]:
                    # The game's own "go to nav point" is on its way: nothing is written. Arrived (half of them
                    # within ARRIVE units), or taken in state 5 after all (a leg came out as it was typed: one
                    # stretch only, but with a leg out the point held makes it walk on): the point is held from
                    # here. Standing still short of it for 4 seconds, not in its first 6: typed again, AGAIN times
                    # at most (to the entire squad when all of them have it, whatever groups the game has put
                    # them in; else to this group's first). Standing, not "no nearer": a way round goes farther
                    # first.
                    if sum(1 for p in at if math.hypot(p[0] - pt[0], p[1] - pt[1]) < ARRIVE) * 2 >= len(at):
                        self.log('strict orders: arrived at the point (%d, %d), held from here' % pt)
                    elif st != 5:
                        if math.hypot(cx - w[9], cy - w[10]) > 1.0:
                            for e in ents:
                                self.want[e][8:11] = [max(w[8], now), cx, cy]
                        elif now - w[8] > 4.0 and now - w[3] > 6.0 and w[7] < AGAIN and now - self.quiet > AFTER:
                            self._go(ents, w, hm, now, 'standing still short of the point (%d, %d)' % pt)
                        continue
                    for e in ents:
                        self.want[e][4] = False
                        self.stand.pop(e, None)
                # Left behind (see the top): "follow me" for a moment, then the point again
                if self.kick.get(gi, 0.0) > now:
                    if st != FORMATION or fol != me:
                        g.write(a + 0xA9, struct.pack('<H', me))
                        g.write(a + 0xCB, bytes([FORMATION]))
                    continue
                if st != STAY or struct.unpack('<2H', g.read(a + 0xDA, 4)) != tuple(pt):
                    g.write(a + 0xDA, struct.pack('<2H', *pt))
                    g.write(a + 0xA9, bytes(2))
                    g.write(a + 0xCB, bytes([STAY]))
                    self._trace(now, gi, '"stay" at (%d, %d)' % tuple(pt), st, fol)
                left = rest = 0                         # standing far from the point: STAND_S seconds, 3 seconds
                for e, p in zip(ents, at):
                    was = self.stand.get(e)
                    if was is None or math.hypot(p[0] - was[1], p[1] - was[2]) > 0.5:
                        self.stand[e] = was = (now, p[0], p[1])
                    if math.hypot(p[0] - pt[0], p[1] - pt[1]) > FAR:
                        left += now - was[0] > STAND_S
                        rest += now - was[0] > 3.0
                if rest == len(ents) and o.u8(a + 0x90) != 1 and now - w[3] > 3.0 and w[7] < AGAIN and now - self.quiet > AFTER:
                    # at rest after all (no leg out: the point alone sets nothing walking): the game's own order
                    for e in ents:
                        self.want[e][4] = True
                    self._go(ents, w, hm, now, 'at rest far from the point (%d, %d)' % pt)
                elif left and now - w[3] > FIRST_S and w[5] < KICKS and now - w[6] > KICK_GAP:
                    times = w[5] + 1
                    for e in ents:
                        self.want[e][5:7] = [times, now]
                        self.stand.pop(e, None)
                    self.kick[gi] = now + KICK_S
                    self.log('strict orders: %d of group %d left standing short of the point (%d, %d): "follow me" for a moment, then the point again' % (
                        left, gi, pt[0], pt[1]))

    def _go(self, ents, w, hm, now, why):
        """the game's own "go to nav point" typed for a point kept (to the entire squad when all of them have that
        point, else to the first of ents)"""
        o = self.o
        pt = w[1]
        n, mates = o.squad()
        same = [e for k, e, p in mates if e != hm and e in self.want and self.want[e][0] == HOLD and self.want[e][1] == pt]
        if len(same) == len([e for k, e, p in mates if e != hm]):
            who, told = 0, same
        else:
            who, told = next((k for k, e, p in mates if e in ents), None), ents
        if who is None:
            return
        again = w[7] + 1
        for e in told:
            self.want[e][4] = True
            self.want[e][7:11] = [again, now + 4.0, -1e9, -1e9]      # (8 seconds before the next)
        self.log('strict orders: %s, "go to nav point" is typed' % why)
        o.send(MOVE, who, 2, 0, float(pt[0]), float(pt[1]), lambda res, code: self._typed())

    def _trace(self, now, gi, what, st, fol):
        """A line in the log for each write, with what was there (those of one group within a second counted
        together): should the game ever fail again, what was written just before is there with its time."""
        t, n = self.told.get(gi, (0.0, 0))
        if now - t < 1.0:
            self.told[gi] = (t, n + 1)
            return
        self.told[gi] = (now, 0)
        self.log('strict orders: group %d put back to %s (it was in state %d, following %d)%s' % (
            gi, what, st, fol, ', %d more before' % n if n else ''))
