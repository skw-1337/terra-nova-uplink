# Strict orders (on unless TN_STRICT_ORDERS=0): the squad keeps the player's last order until he gives another.
#
# What the game does (English exe; the same code in the French one, the addresses from orders.py's signatures). A
# squad is an AI group (0x170 bytes: +0xCB its state, +0xCC the state kept aside, +0xA9 the entity it follows, +0x91
# where it goes, +0x95 its path record, +0xDA the point it holds, +0x90 "in a fight"), and an order only sets that
# state: follow me / formation 8 (following the player), stay at location 4, go to nav point 1 with a destination
# (5 during a fight). The group then changes it by itself. Its routine that ends a move (0x256C90: the destination
# reached, or the group stopped on the spot) puts a group told to go back in state 1, free to attack: with enemies
# at contact that came about every 2 seconds, and the squad stopped for good 20 units short of the point (measured,
# mission 21, four enemy soldiers at contact; with no enemy near it went all the way). Other messages of the group's
# handler (0x254871) turn "stay" and "formation" into state 1 as well.
#
# So the bridge remembers what the player last told each squadmate (the wheel's orders as it sends them, his own COMM
# keys read from the game's order block) and, ten times a second, puts the group back as that order left it:
# - move there: followed entity 0, state 5 in a fight (out of one the game's own 1 is left), the destination, and the
#   path the group had to it taken up again (the path record's byte 0 = 1, its dword +1 = the destination), until
#   half of those sent are within 3.5 units of the point; then they are told to stay there (state 4, the held point =
#   the point). Measured: arrived in 34 s under fire, then within 1 to 3 units of the point. A path used up short of
#   the point cannot be made again from here: after 4 seconds without getting nearer the order is given again with the
#   game's own keys.
# - hold position: state 4 and the held point.
# - follow me, assume formation: state 8, following the player.
# - attack my target: the game's own way (state 1, a task "attack that group") while the target lives; once it is down
#   the order kept before it comes back (the squad returns to the player, to its point...). A target with no AI of its
#   own (a building, locked with the game's keys: the wheel takes none) cannot be told dead from alive here: that
#   attack is the game's own way to the end, and nothing comes back after it.
# Take cover and retreat are left as the game carries them out (they end the order kept before).
# The group's state does not hold a squadmate who has already gone after an enemy: one who stays more than 16 units
# from the player he is to follow, or 12 from the point he is to hold, for 3 seconds without coming, is given his
# order again with the game's own keys (he alone), once.
# The squadmates aim, shoot and dodge by themselves throughout: only where they go is held. Nothing is written in a
# group that is not on the player's side, nor outside a mission, nor while the game is paused or in a menu. In co-op
# the squadmate the guest plays is left out: no order is kept for him, he is never called back.
import math
import struct
import time

from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM

GO, STAY, FORMATION = 5, 4, 8
ARRIVE = 3.5                       # units from the point: arrived
LEASH_FOLLOW, LEASH_STAY = 16.0, 12.0   # units from the player / from the held point: gone astray ...
LEASH_S, AGAIN_S = 3.0, 8.0        # ... once it has lasted that long; no second recall before that
NAMES = {MOVE: 'move there', HOLD: 'hold position', FOLLOW: 'follow me'}


class Strict:
    def __init__(self, o, log=print, human=lambda: 0):
        self.o, self.log = o, log
        self.human = human         # the squadmate a person plays (co-op's guest; 0: none): his entity, never held
        self.want = {}             # squadmate's entity -> [order, (x, y) or None, arrived, time given]
        self.block = None          # the game's order block as last seen (16 bytes)
        self.far = {}              # squadmate's entity -> since when he is beyond his leash
        self.seen = {}             # squadmate's entity -> [x, y, when, on his way then]: is he coming?
        self.called = set()        # those called back already, until they have been back within their leash
        self.fixes = {}            # order -> times the group was put back, since the last line in the log
        self.said = 0.0

    def ready(self):
        o = self.o
        return o.ok and o.groups is not None

    def clear(self):
        self.want.clear()
        self.far.clear()
        self.seen.clear()
        self.called.clear()
        self.block = None

    @staticmethod
    def _move(pt, now):
        """move there: [.., the point, arrived, when given, the nearest they came, when, times given again since]"""
        return [MOVE, (int(pt[0]), int(pt[1])), False, now, 1e9, now, 0]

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
                self.seen.pop(e, None)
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
        self._set(order, e, x, y, time.time(), struct.unpack_from('<H', self.block, 8)[0] if order == ATTACK else 0)

    def _strays(self, ents, ref, limit, now):
        """Those of ents gone astray: farther than limit from the point ref and not on their way to it, for LEASH_S
        seconds. One who trails behind a player running off is on his way, not astray. Each is named once: not
        again until he has been back within the limit, or was given another order."""
        o = self.o
        out = []
        for e in ents:
            x, y = (v / 65536.0 for v in struct.unpack('<2i', o.g.read(o.master + 0x25 * e + 0xF, 8)))
            d = math.hypot(x - ref[0], y - ref[1])
            s = self.seen.get(e)
            if s is None or now - s[2] > 2.5:           # (not looked at for a while: seen anew)
                s = self.seen[e] = [x, y, now, True]
            elif now - s[2] >= 1.0:                     # on his way: half a unit a second towards it, or more
                step = ((x - s[0]) * (ref[0] - x) + (y - s[1]) * (ref[1] - y)) / max(d, 0.01)
                s[:] = [x, y, now, step / (now - s[2]) > 0.5]
            if d <= limit:
                self.far.pop(e, None)
                self.called.discard(e)
            elif s[3] or e in self.called:
                self.far.pop(e, None)
            elif now - self.far.setdefault(e, now) > LEASH_S:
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
        if e is not None and res != 0:                  # not taken (the player at the COMM menu...): once more,
            self.called.discard(e)                      # no sooner than AGAIN_S after
            self.far[e] = time.time() + AGAIN_S - LEASH_S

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
            fixed = False
            if w[0] == ATTACK:                          # free to attack until the target is down, then the order before
                t = o.master + 0x25 * w[1]
                if o.u8(t) and o.u8(t + 0x21):
                    continue
                for e in ents:
                    was = self.want[e][4] if self.want[e][0] == ATTACK else None
                    if was:
                        was[3] = now
                        if was[0] == MOVE:              # (on its way again from here: nothing counted yet)
                            was[4:7] = [1e9, now, 0]
                        self.want[e] = was
                    else:
                        del self.want[e]
                self.log('strict orders: the target is down, back to %s' % (NAMES.get(w[4][0], 'the game\'s own way') if w[4] else 'the game\'s own way'))
                continue
            if w[0] == FOLLOW:
                if st != FORMATION or fol != me:
                    g.write(a + 0xA9, struct.pack('<H', me))
                    g.write(a + 0xCB, bytes([FORMATION]))
                    fixed = True
                px, py = struct.unpack('<2i', g.read(o.master + 0x25 * me + 0xF, 8))
                for e in self._strays(ents, (px / 65536.0, py / 65536.0), LEASH_FOLLOW, now)[:1]:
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
                    fixed = True
                for e in self._strays(ents, w[1], LEASH_STAY, now)[:1]:      # back to the point, then he stays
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
                # With no fight on, the game's own state for a move (1) is left as it is; in a fight only 5 goes on.
                going = (GO,) if o.u8(a + 0x90) == 1 else (GO, 1)
                if st not in going or fol != 0 or struct.unpack('<2H', g.read(a + 0x91, 4)) != pt:
                    g.write(a + 0xA9, bytes(2))
                    if st not in going:
                        g.write(a + 0xCB, bytes([GO]))
                    g.write(a + 0x91, struct.pack('<2H', *pt))
                    p = o.u32(a + 0x95)
                    if 0x100000 < p < 0x2000000:        # (the path it had to that point is taken up again)
                        g.write(p + 1, struct.pack('<2H', *pt))
                        g.write(p, b'\x01')
                    fixed = True
                # Its path used up short of the point (seen: one squadmate stopped 14 units from his), nothing here
                # can make another: after 4 seconds without getting nearer, the order is given again with the game's
                # own keys, as the player would (the game then finds a path from where they stand). Twice at most:
                # still no nearer after that (a point they cannot reach), they stay where the nearest of them is.
                d = sum(far) / len(far)
                if d < w[4] - 0.5:
                    for e in ents:
                        self.want[e][4:7] = [d, now, 0]
                elif now - w[5] > 4.0 and w[6] >= 2:
                    x, y = struct.unpack('<2i', g.read(o.master + 0x25 * ents[far.index(min(far))] + 0xF, 8))
                    for e in ents:
                        self.want[e] = [HOLD, (x >> 16, y >> 16), False, now]
                    self.called.update(ents)            # (nor called back to it one by one)
                    self.log('strict orders: no way nearer to the point (%d, %d), they stay where they are' % pt)
                elif now - w[5] > 4.0:
                    n, mates = o.squad()
                    ks = [k for k, e, p in mates if e in ents]
                    who = 0 if len(ks) == len(mates) else (ks[0] if ks else None)
                    if who is not None:
                        again = w[6] + 1
                        for e in ents:
                            self.want[e][4:7] = [d, now + 4.0, again]            # (8 seconds before the next)
                        self.log('strict orders: no nearer to the point (%d, %d) for 4 s, the order is given again' % pt)
                        o.send(MOVE, who, 2, 0, float(pt[0]), float(pt[1]), lambda res, code: self._again())
            if fixed:
                self.fixes[w[0]] = self.fixes.get(w[0], 0) + 1
        if self.fixes and now - self.said > 10.0:
            self.said = now
            self.log('strict orders: ' + ', '.join('%s put back %d times' % (NAMES.get(k, k), v) for k, v in self.fixes.items()))
            self.fixes = {}
