# Strict orders (on unless TN_STRICT_ORDERS=0): the squad keeps the player's last order until he gives another.
#
# What the game does (English exe; the same code in the French one, the addresses from orders.py's signatures). A
# squad is an AI group (0x170 bytes: +0xCB its state, +0xCC the state kept aside, +0xA9 the entity it follows, +0x91
# where it goes, +0x95 its path record, +0xDA the point it holds, +0x90 a path being handed out), and an order only
# sets that state: follow me / formation 8 (following the player), stay at location 4, go to nav point 1 or 5 with a
# destination (5 when a path is being handed out as the order comes: a squad on the move, most of the time). The
# group then changes it by itself: messages of its handler (0x254871) turn "stay" and "formation" into state 1, free
# to attack, and a move taken in state 5 ends after one stretch of the way (its routine 0x256C90), the squad left
# standing there or brought back to the player. Measured on 29/11/2026, mission 21, a point 30 units away: 20 units
# short of it, with four enemy soldiers at contact and with no enemy near alike.
#
# So the bridge remembers what the player last told each squadmate (the wheel's orders as it sends them, his own COMM
# keys read from the game's order block) and, ten times a second, sees to it:
# - follow me, assume formation: the group put back in state 8, following the player.
# - hold position: the group put back in state 4 with its held point.
# - move there: the way to the point is the game's own, untouched (every write tried on it made a walk out of a
#   fight worse at one time or another: see tick). A squad that stands still short of the point for 4 seconds is
#   given the order again with the game's own keys, twice at most for one order (measured: arrived in 27, 32 and
#   35 s under fire, in 31 s from rest with no enemy near). Once half of those sent are within 3.5 units of the
#   point they are told to stay there (state 4, the held point = the point). Not solved: a squad still gathering on
#   the player when it is sent off (just after "follow me", or as he runs) walks some 10 units and is brought back
#   to him by the game, whatever is given again.
# - attack my target: the game's own way (state 1, a task "attack that group") while the target lives; once it is down
#   the order kept before it comes back (the squad returns to the player, to its point...). A target with no AI of its
#   own (a building, locked with the game's keys: the wheel takes none) cannot be told dead from alive here: that
#   attack is the game's own way to the end, and nothing comes back after it.
# Take cover and retreat are left as the game carries them out (they end the order kept before).
# The group's state does not hold a squadmate who has already gone after an enemy: one who stays more than 16 units
# from the player he is to follow, or 12 from the point he is to hold, for 10 seconds without coming nearer (and not
# because the player himself ran off), is given his order again with the game's own keys (he alone), once.
# The squadmates aim, shoot and dodge by themselves throughout: only where they go is held. Nothing is written in a
# group that is not on the player's side, nor outside a mission, nor while the game is paused or in a menu. In co-op
# the squadmate the guest plays is left out: no order is kept for him, he is never called back.
import math
import struct
import time

from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM

STAY, FORMATION = 4, 8
ARRIVE = 3.5                       # units from the point: arrived
AGAIN = 2                          # a move is given again that many times at most (the game's keys typed each time)
QUIET = 1.5                        # seconds after an order in which nothing is written (the game takes it in)
AFTER = 3.0                        # ... and in which the bridge gives no order of its own
LEASH_FOLLOW, LEASH_STAY = 16.0, 12.0   # units from the player / from the held point: gone astray ...
LEASH_S, LEASH_COME = 10.0, 2.0    # ... once it has lasted that long without his coming that much nearer
NAMES = {MOVE: 'move there', HOLD: 'hold position', FOLLOW: 'follow me'}


class Strict:
    def __init__(self, o, log=print, human=lambda: 0, quiet=QUIET):
        self.o, self.log = o, log
        self.human = human         # the squadmate a person plays (co-op's guest; 0: none): his entity, never held
        self.want = {}             # squadmate's entity -> [order, (x, y) or None, arrived, time given]
        self.block = None          # the game's order block as last seen (16 bytes)
        self.far = {}              # squadmate's entity -> (since when he is beyond his leash, where he was, where it was)
        self.called = set()        # those called back already, until they have been back within their leash
        self.quiet_s = quiet       # nothing is written for that long after an order (0: at once, for the checks)
        self.quiet = 0.0           # when an order was last taken by the game (the wheel's, the player's keys, ours)
        self.told = {}             # group -> (when a write in it was last put in the log, those since)

    def ready(self):
        o = self.o
        return o.ok and o.groups is not None

    def clear(self):
        self.want.clear()
        self.far.clear()
        self.called.clear()
        self.block = None

    @staticmethod
    def _move(pt, now):
        """move there: [.., the point, arrived, when given, when they last moved, times given again, where they
        were then (x, y)]"""
        return [MOVE, (int(pt[0]), int(pt[1])), False, now, now, 0, -1e9, -1e9]

    def back(self):
        """The game's clock went back: a save was loaded or the mission begun again. The orders kept were given in
        the game that is gone; the one that came has its own (the group's state, as saved)."""
        if self.want:
            self.log('strict orders: the clock of the game went back (a save loaded, the mission begun again), the orders kept are dropped')
        self.clear()

    def _set(self, order, who_entity, x, y, now, target=0):
        """who_entity: 0 every squadmate; target: the entity to attack"""
        n, mates = self.o.squad()
        hm = self.human()
        for k, e, p in mates:
            if who_entity in (0, e):
                self.far.pop(e, None)
                self.called.discard(e)
                if e == hm:                             # (a person: he goes where he likes)
                    self.want.pop(e, None)
                elif order == MOVE:
                    self.want[e] = self._move((x, y), now)
                elif order == HOLD:
                    self.want[e] = [HOLD, None, False, now]
                elif order in (FOLLOW, FORM):
                    self.want[e] = [FOLLOW, None, False, now]
                elif order == ATTACK and target and self.o.u8(self.o.master + 0x25 * target + 0x21):
                    was = self.want.get(e)              # the order before it comes back once the target is down
                    if was and was[0] == ATTACK:
                        was = was[4]
                    self.want[e] = [ATTACK, target, False, now, was]
                else:
                    self.want.pop(e, None)

    def given(self, order, who, x=0.0, y=0.0):
        """an order of the wheel the game has just taken (who: 0 the squad, 1-3 squadmate k)"""
        if not self.ready():
            return
        n, mates = self.o.squad()
        e = next((m for k, m, p in mates if k == who), None) if who else 0
        if e is None:
            return
        self.block = self.o.g.read(self.o.order, 16)
        self.quiet = time.time()
        self._set(order, e, x, y, time.time(), struct.unpack_from('<H', self.block, 8)[0] if order == ATTACK else 0)

    def _strays(self, ents, ref, limit, now):
        """Those of ents gone astray: farther than limit from the point ref (the player they follow, the point they
        hold) for LEASH_S seconds in which they came no LEASH_COME units nearer. The stretch begins anew when the
        point itself has moved 3 units (the player ran off: they trail behind, that is not astray). Each is named
        once: not again until he has been back within the limit, or was given another order."""
        o = self.o
        out = []
        for e in ents:
            x, y = (v / 65536.0 for v in struct.unpack('<2i', o.g.read(o.master + 0x25 * e + 0xF, 8)))
            d = math.hypot(x - ref[0], y - ref[1])
            if d <= limit:
                self.far.pop(e, None)
                self.called.discard(e)
                continue
            f = self.far.get(e)
            if e in self.called:
                self.far.pop(e, None)
            elif f is None or math.hypot(ref[0] - f[3], ref[1] - f[4]) > 3.0:
                self.far[e] = (now, x, y, ref[0], ref[1])
            elif now - f[0] > LEASH_S:
                if ((x - f[1]) * (ref[0] - x) + (y - f[2]) * (ref[1] - y)) / d > LEASH_COME:
                    self.far[e] = (now, x, y, ref[0], ref[1])       # (on his way: another stretch)
                else:
                    out.append(e)
        return out

    def _recall(self, e, order, pt, now):
        """The group's state is held, but a squadmate gone after an enemy stays on his own errand (seen: 42 units
        from the player the squad was following). His order is given to him again with the game's own keys, as the
        player would (the game then drops what he was at); he alone: from then on a group of his own. Once only:
        the keys take the player's own Shift, Ctrl and Alt off for their time, and the squadmate answers aloud."""
        o = self.o
        n, mates = o.squad()
        k = next((k for k, m, p in mates if m == e), None)
        if k is None:
            return
        self.called.add(e)
        self.far.pop(e, None)
        self.log('strict orders: squadmate %d has gone astray, %s is given to him again' % (k, NAMES.get(order, order)))
        o.send(order, k, 2 if order == MOVE else 0, 0, float(pt[0]) if pt else 0.0, float(pt[1]) if pt else 0.0,
               lambda res, code, e=e: self._again(e, res))

    def _again(self, e=None, res=0):
        """an order given again by tick(): the game's order block is ours, not the player's"""
        self.block = self.o.g.read(self.o.order, 16)
        self.quiet = time.time()
        if e is not None and res != 0:                  # not taken (the player at the COMM menu...): once more,
            self.called.discard(e)                      # after another stretch of LEASH_S
            self.far.pop(e, None)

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
                        if was[0] == MOVE:              # (on its way again from here: nothing counted yet)
                            was[4:8] = [now, 0, -1e9, -1e9]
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
                px, py = struct.unpack('<2i', g.read(o.master + 0x25 * me + 0xF, 8))
                for e in self._strays(ents, (px / 65536.0, py / 65536.0), LEASH_FOLLOW, now)[:1]:
                    if now - self.quiet > AFTER:
                        self._recall(e, FOLLOW, None, now)
            elif w[0] == HOLD or (w[0] == MOVE and w[2]):
                if w[1] is None:                        # the point the game itself took for "stay at location"
                    if st == STAY:
                        w[1] = struct.unpack('<2H', g.read(a + 0xDA, 4))
                    elif now - w[3] > 1.0:
                        w[1] = struct.unpack('<2H', g.read(a + 0x12, 4))
                    else:
                        continue
                    for e in ents:
                        self.want[e][1] = w[1]
                if st != STAY or struct.unpack('<2H', g.read(a + 0xDA, 4)) != tuple(w[1]):
                    g.write(a + 0xDA, struct.pack('<2H', *w[1]))
                    g.write(a + 0xA9, bytes(2))
                    g.write(a + 0xCB, bytes([STAY]))
                    self._trace(now, gi, '"stay" at (%d, %d)' % tuple(w[1]), st, fol)
                for e in self._strays(ents, w[1], LEASH_STAY, now)[:1]:      # back to the point, then he stays
                    if now - self.quiet > AFTER:
                        self.want[e] = self._move(w[1], now)
                        self._recall(e, MOVE, w[1], now)
            elif w[0] == MOVE:
                pt = tuple(w[1])
                near = 0
                far = []
                for e in ents:
                    x, y = struct.unpack('<2i', g.read(o.master + 0x25 * e + 0xF, 8))
                    far.append(math.hypot(x / 65536.0 - pt[0], y / 65536.0 - pt[1]))
                    if far[-1] < ARRIVE:
                        near += 1
                if near * 2 >= len(ents):
                    for e in ents:
                        self.want[e][2] = True          # arrived: they stay there (next look)
                    self.log('strict orders: arrived at the point (%d, %d), told to stay there' % pt)
                    continue
                # The way there is the game's own, untouched. Every write tried on it (state 5 forced, 5 kept
                # aside in +0xCC, the destination and the path put back, the order taken with +0x90 at 0) made a
                # walk out of a fight worse than the game's at one time or another (measured 29/11: it walks a
                # stretch of the way, plans the next in its state 1, and a state held against it stops that).
                # The game alone often stops a squad short of the point (one that was following: about 10 units on,
                # measured with no enemy near; 20 units short under fire). A squad that stands still short of the
                # point for 4 seconds is given the order again with the game's own keys, as the player would (the
                # game then finds a way from where they stand: arrived in 27 and 35 s under fire). AGAIN times
                # at most for one order, and not in its first 6 seconds (the game starts slowly). Standing still,
                # not "no nearer": a way round takes them farther first.
                cx = cy = 0.0
                for e in ents:
                    x, y = struct.unpack('<2i', g.read(o.master + 0x25 * e + 0xF, 8))
                    cx += x / 65536.0 / len(ents); cy += y / 65536.0 / len(ents)
                # (Given again as soon as the game's record shows the move dropped - no longer state 5, the
                # destination put where the squad stands - was tried too: a squad still gathering on the player
                # when it is sent off is brought back to him by the game whatever is asked, five times in a row.)
                if math.hypot(cx - w[6], cy - w[7]) > 1.0:
                    for e in ents:
                        self.want[e][4], self.want[e][6], self.want[e][7] = max(w[4], now), cx, cy
                elif now - w[4] > 4.0 and now - w[3] > 6.0 and w[5] < AGAIN and now - self.quiet > AFTER:
                    # (to the entire squad when all of them have that order, whatever groups the game has put
                    # them in: once for all, and the squad is one group again; else to this one's first)
                    n, mates = o.squad()
                    same = [e for k, e, p in mates if e != hm and e in self.want and self.want[e][0] == MOVE
                            and tuple(self.want[e][1]) == pt]
                    if len(same) == len([e for k, e, p in mates if e != hm]):
                        who, told = 0, same
                    else:
                        who, told = next((k for k, e, p in mates if e in ents), None), ents
                    if who is not None:
                        again = w[5] + 1
                        for e in told:
                            self.want[e][4:6] = [now + 4.0, again]               # (8 seconds before the next)
                        self.log('strict orders: standing still short of the point (%d, %d), the order is given again' % pt)
                        o.send(MOVE, who, 2, 0, float(pt[0]), float(pt[1]), lambda res, code: self._again())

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
