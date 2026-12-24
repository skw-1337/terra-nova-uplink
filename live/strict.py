# Strict orders (TN_STRICT_ORDERS=1, the launcher's switch): the squad keeps the player's last order until he gives another.
# With or without the order wheel: the orders given with the game's own interface (its COMM panel, its Alt keys; the
# co-op host's too) are read in the game's order block (see below), the wheel's are told by the bridge (given).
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
# - hold position: each group held in state 4 where it stands: its point is the middle of its squadmates once the
#   game has taken the order in (QUIET: it puts squadmates in groups, joins them...). One point per group, as the
#   game does (0x2555F5: each group keeps its own place): a squadmate posted at a door 40 units from the others stays
#   at his door. Nothing is ever typed for it and nobody is set walking. Not the game's own point either: a group
#   that walked to a point of ours still "is", for the game, where it set off, and its "stay at location" sent the
#   squad back there (seen 30/11/2026).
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
#   again, then the point; twice an order at most. Not with the player far from the point (more than KICK_NEAR):
#   following him walks them back to him (mission 5, 12/12/2026: 11 units from the point, back 135 to him); the
#   game's own "go to nav point" is typed instead (AGAIN times at most, as above).
# - attack my target: the game's own way (state 1, a task "attack that group") while the target lives; once it is down
#   the order kept before it comes back (the squad returns to the player, to its point...). A target with no AI of its
#   own (a building, locked with the game's keys: the wheel takes none) cannot be told dead from alive here: that
#   attack is the game's own way to the end, and nothing comes back after it.
#   A far point (more than LEAP_MIN squares, |dx| + |dy|): the game's own way there is an L, its route finder's
#   coarse grid knowing four directions only (mission 5, 135 units: 200 to 214 walked, up to 37 to 50 off the straight
#   line; one time in three stuck 50 to 60 short). So, on the way, the group's own place (+0x12) is put LEAP squares
#   ahead of its squadmates on the straight line, again as they come within LEAP_AGAIN of it: they then walk to
#   their places in it by their own route finder (a place 20 squares or more away: its coarse grid, an L again but
#   a short one), at their full pace (the group moves its place by itself only when every squadmate has nearly
#   reached his: 0.7 unit/s). The game measures from that place too: which enemy squads count the squad within 30
#   of theirs (aiperc_25607C) is then reckoned from up to 40 squares ahead of it. A lead of 16 (near the game's own,
#   some 9) was tried: it fails, the squad stopping short (mission 5, 2 of 2, 18 and 33 short). The game's
#   destination (+0x91) stays the point: no "arrived" short of it. Nothing while they fight (the order slot not
#   "go to", +0x24 0x20) nor a second after; then on again from where they are. Measured 12/12/2026, hidden, the
#   real bridge: mission 5, 135 units: arrived in 170 s, 8 to 9 off the line (the game's own: 152 to 162 s, 36 to
#   50 off, one time in three stuck 50 to 60 short); mission 30, 105 units: 105 s and 5 to 8 off (the game's own:
#   126 s, 12 to 18 off). Off with the launcher's "Shorter squad routes" (TN_ROUTES=0).
#   The point is written as soon as the game's own record shows the order (SOON, _taken), and the group's place moved
#   at once the first time, not QUIET and LEAP_CALM later: until then the squad ran on towards the point before
#   (mission 30, 15/12/2026, an order given on the way to another: 16 to 18 units the wrong way, 4 times out of 4;
#   5 times out of 5 turned round at once so).
# - following him from far (15/12/2026, TN_ROUTES too; also as a mission begins, with no order): by itself the game
#   gives the squad short stretches behind him, and its squadmates run no faster than he does (2.3 units/s at best,
#   he 2.4, 3 and more with his jets): they never made up what they lost at the start. Their group's place is put
#   on his own way, near him (_lead), and the ones more than PACE_ON units behind run faster (squad_pace.py).
#   Nothing of it while they fight, but for one left very far (PACE_FIGHT), nor while one climbs a cliff.
# (+0x90, "a leg out" above: what the game sets there is "engaged in a fight"; the squad then walks in legs.)
# Take cover and retreat are left as the game carries them out (they end the order kept before).
# No order is typed for a squadmate who lags or wanders (the rule of 29/11: "his order again after 10 seconds far"):
# the squad sets off one after the other, the last one 10 seconds and more after the order, and an order that reaches
# a squadmate while the game works out his way leaves him standing for good (seen 30/11/2026, and in co-op).
# The squadmates aim, shoot and dodge by themselves throughout: only where they go is held. Nothing is written in a
# group that is not on the player's side, nor outside a mission, nor while the game is paused or in a menu. In co-op
# the squadmate the guest plays is left out: no order is kept for him. Nor for one the game flies out (his pilot
# record's state word 2, the COMM panel's "EVAC MODE": his suit lives on in the air) or dead (any state but 1).
#
# The player's own COMM keys, read in the game's order block (+0 code, +2 flags, +4 who, +6 group, +8 its target,
# +0xC a parameter) and the COMM menu's bytes (+0 open, +1 who): opening the menu (F1-F3 a squadmate, F4 the squad)
# puts whom it is for in the flags (0x400 one, 0x200 the squad) and leaves the last order's code in place; a submenu
# clears the code; an order writes code, who and parameter; closing the menu clears the flags (0x25EF14, 0x25F7E8,
# 0x25F944). So an order is taken once the menu has closed, for whom the flags said while it was open (an Alt key,
# with no menu: the squad), and only a new one: its code or what it is on changed, or a submenu was gone through
# (the same order again). Opened and closed with nothing chosen, nothing changes. An order that waits for the player
# to show its target (follow object, attack this, move here...) counts once the game has its target, not if he gives
# up on it: a target shown sets +0x18, the time the menu then closes by itself (0x25F0AC after each of the game's five
# picks, 0x25F2B8), and opening the menu clears it (0x25F02D), so the same target again counts too (follow me and the
# tactics leave +8 as it was). The game gives that order at the click, three quarters of a second before the menu
# closes: from the question to the menu's end nothing is written. The flags' low bits say when (ASKS: the game's own
# test, 0x25F875), not the code: the menu opened again leaves the last order's there. Then:
# - kept in force: follow me, assume formation, stay at location (as "hold position"), go to nav point, attack my
#   target (as the wheel's);
# - left as it is: fire at will, return fire only, hold fire, the formation shapes, the ASF orders (none of them moves
#   the squad: only its rules of engagement +0xC9 and the like), and status check (not an order);
# - ended, the game's own way from there on: rush, aggressive, cautious attack, take cover, retreat, go to pickup,
#   follow object, follow this path, attack this, join, split off, the special orders; for now also stop and wait
#   (at rest, 01/12/2026: state 4 where the group stands, but a squadmate in a group of his own was put in state 8
#   following nobody and walked 5 units) and move here (not measured).
# Keys of the bridge (the wheel's, these, co-op's) are told from his: orders.py counts the orders it types and keeps
# the order block as their keys left it.
import math
import struct
import time

from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM

STAY, FORMATION = 4, 8
QUIET = 1.5                        # seconds after an order in which nothing is written (the game takes it in)
SOON = 0.5                         # ... but for a point to walk to, once the game's own record shows the order (see _taken)
AFTER = 3.0                        # ... and in which the bridge types no order of its own
ARRIVE = 3.5                       # units from the point: arrived
AGAIN = 2                          # "go to nav point" is typed again that many times at most for one order
FAR = 6.0                          # units from the point held: not there yet
STAND_S, FIRST_S = 8.0, 12.0       # standing that long while FAR, the order that old: left behind (see tick)
KICK_S, KICKS, KICK_GAP = 2.5, 2, 15.0   # ... then "follow me" for that long, that many times an order, that far apart
KICK_NEAR = 20.0                   # ... only with the player that near the point (else "follow me" walks them to him)
LEAP_MIN, LEAP, LEAP_AGAIN, LEAP_END = 24, 40, 30, 3   # a straight way (see the top): squares |dx| + |dy|
LEAP_CALM = 1.0                    # seconds of "go to" (no fight) before the group's place is moved again
LEAD_FROM, LEAD_BACK = 8.0, 4.0    # following him from far (see _lead)
PACE_ON, PACE_OFF, PACE_FIGHT = 8.0, 5.0, 15.0     # a squadmate that far behind runs faster, until that near (squad_pace.py)
LEAD_STUCK, LEAD_OFF = 4.0, 10.0   # ... no nearer its place in that many seconds: left to the game for that long
NAMES = {HOLD: 'the point held', FOLLOW: 'follow me'}
# the game's order codes (its COMM menu; the tactics and the rules of engagement are one code, 0x0A, and a parameter)
KEEP = -1                                                    # (an order that leaves the one kept as it is)
OWN = {0x07: FOLLOW, 0x0D: MOVE, 0x13: ATTACK}               # follow me, go to nav point, attack my target
TACTIC = {6: FORM, 7: HOLD, 8: KEEP, 9: KEEP, 10: KEEP}      # assume formation, stay at location; fire at will,
                                                             # return fire only, hold fire (1-5: rush ... retreat)
KEPT = (0x1E, 0x28, 0x29, 0x2A)                              # the formation shapes (tight, wing...), the ASF orders
STATUS = 0x43                                                # status check: not an order
AIM = (0x02, 0x04, 0x09, 0x0C, 0x11, 0x19, 0x1A, 0x3C, 0x44)   # orders that wait for a target the player shows
PICKED = 0x18                                                # the block's dword set when a target shown sends one
ASKS = 0x3F                                                  # the block's flags from the menu's question to its end
ONE, ALL = 0x0400, 0x0200                                    # the block's flags, the menu open: one squadmate, the squad


def wanted(env):
    """(the order wheel, strict orders) as the launcher asked (env: the bridge's environment): the wheel off unless
    TN_ORDER_WHEEL=1; strict orders with TN_STRICT_ORDERS=1, the wheel on or off (the bridge then makes the game's
    orders reader, orders.Orders, for them alone: nothing of the wheel). The launcher always says one or the other
    (its switch, on unless turned off; 0 in a demo or the benchmark); a bridge started without it (the prototype
    .bat files, the rig's and other tools) writes nothing in the squad's groups, as when strict orders needed the
    wheel (14/12/2026)"""
    return env.get('TN_ORDER_WHEEL') == '1', env.get('TN_STRICT_ORDERS') == '1'


class Strict:
    def __init__(self, o, log=print, human=lambda: 0, quiet=QUIET, straight=True, lead=True,
                 soon=True, pace=None, me=None):
        self.o, self.log = o, log
        self.human = human         # the squadmate a person plays (co-op's guest; 0: none): his entity, never held
        self.me = me or (lambda: o.u16(o.pid + 2))     # the player's entity (co-op's host: never his guest's, coop_guest.host_entity)
        self.want = {}             # squadmate's entity -> the order kept (follow: [FOLLOW, ..]; a point: see _point)
        self.block = None          # the game's order block as last taken (16 bytes): his own orders change it
        self.to = None             # whom the COMM menu was last seen open for (0 the squad, else his entity)
        self.fresh = False         # ... and a submenu was gone through meanwhile: what comes next is an order anew
        self.sent_n = getattr(o, 'sent_n', 0)    # the orders the bridge has typed, as last seen (orders.py)
        self.quiet_s = quiet       # nothing is written for that long after an order (0: at once, for the checks)
        self.quiet = 0.0           # when an order was last taken by the game (the wheel's, the player's keys, ours)
        self.told = {}             # group -> (when a write in it was last put in the log, those since)
        self.stand = {}            # squadmate's entity -> (since when he stands, where)
        self.kick = {}             # group -> until when it is told "follow me" to set it going again
        self.straight = straight   # far points walked to in a straight way (see the top)
        self.leaps = {}            # group -> the straight way it is on (see _straight)
        self.lead = lead           # a squad that follows him from far: its place put near him (see _lead)
        self.soon = soon           # a point written as soon as the game has the order (see _taken)
        self.pace = pace           # what makes a squadmate far behind him run faster (squad_pace.Pace; None: nothing)
        self.late = set()          # the squadmates it is for now
        self.trail = []            # where he walked lately, a point a unit (x, y)
        self.leads = {}            # group -> (when its place was last put near him, where)
        # the game's groups: their table ends where its AI records begin (32 of them, 0x170 bytes each)
        n = (o.ai - o.groups) // 0x170 if getattr(o, 'ai', None) and getattr(o, 'groups', None) else 0
        self.ngroups = n if 0 < n <= 64 else 32

    def ready(self):
        o = self.o
        return o.ok and o.groups is not None

    def clear(self):
        self.want.clear()
        self.stand.clear()
        self.kick.clear()
        self.leaps.clear()
        self.leads.clear()
        self.late = set()
        if self.pace: self.pace.off()
        self.trail = []
        self.block, self.to, self.fresh = None, None, False
        self.sent_n = getattr(self.o, 'sent_n', 0)

    @staticmethod
    def _point(pt, now, way=False, here=False):
        """a point to hold: [HOLD, the point (None: not taken yet), -, when given, the game's own "go to nav point"
        is on its way there (nothing written meanwhile), times set going again by "follow me", when last, times the
        game's order was typed again, when they last moved, where they were then (x, y), here: "hold position" (where
        the group stands; nobody set walking to it, nothing typed)]"""
        return [HOLD, None if pt is None else (int(pt[0]), int(pt[1])), False, now, way, 0, 0.0, 0, now, -1e9, -1e9, here]

    def back(self):
        """The game's clock went back: a save was loaded or the mission begun again. The orders kept were given in
        the game that is gone; the one that came has its own (the group's state, as saved)."""
        if self.want:
            self.log('strict orders: the clock of the game went back (a save loaded, the mission begun again), the orders kept are dropped')
        self.clear()

    def _mates(self):
        """the squadmates looked after, (k, entity, pilot): the game's squad less those no longer in it (the pilot
        record's state word: 1 in the squad; 2 "EVAC MODE", the game flies the suit out; else dead)"""
        o = self.o
        n, mates = o.squad()
        if not mates:
            return []
        rec = o.g.read(o.pilots, 0x32 * 4)
        return [(k, e, p) for k, e, p in mates if struct.unpack_from('<H', rec, 0x32 * k)[0] == 1]

    def _groups(self, who):
        """the records of the groups an order is for (who: 0 the squad, 1-3 squadmate k), the guest's own left out"""
        o = self.o
        hm = self.human()
        out = set()
        for k, e, p in self._mates():
            if who in (0, k) and e != hm and o.u8(o.master + 0x25 * e):
                b = o.u8(o.master + 0x25 * e + 0x21)
                if b:
                    gi = o.u8(o.ai + 0x14E * b + 6)
                    a = o.groups + 0x170 * gi
                    if gi < self.ngroups and o.u8(a + 7) == 1:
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
        """who_entity: 0 every squadmate; order None: nothing kept, the game's own way; target: the entity to attack;
        way: a "move there" the game took as its own "go to nav point" (False: as "hold position", see move_keys)"""
        o = self.o
        hm = self.human()
        for k, e, p in self._mates():
            if who_entity in (0, e):
                self.stand.pop(e, None)                 # (standing is counted from the order on)
                if e == hm:                             # (a person: he goes where he likes)
                    self.want.pop(e, None)
                elif order == MOVE:
                    self.want[e] = self._point((x, y), now, way)
                elif order == HOLD:                     # (where his group stands: taken in tick, once the order is in)
                    self.want[e] = self._point(None, now, here=True)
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
        e = next((m for k, m, p in self._mates() if k == who), None) if who else 0
        if e is None:
            return
        now = time.time() if now is None else now
        self._typed(now)
        self._set(order, e, x, y, now, struct.unpack_from('<H', self.block, 8)[0] if order == ATTACK else 0,
                  typed in (None, MOVE))

    def _typed(self, now=None):
        """keys of the bridge have just been taken: the game's order block is ours, not the player's (as they left
        it, kept by orders.py: one of his own may have come since). An order refused before its keys (busy, no
        target...) left the block as it was: what was last taken stays"""
        o = self.o
        n, blk = getattr(o, 'sent_n', 0), getattr(o, 'sent_block', None)
        if n != self.sent_n or blk is None or self.block is None:
            self.sent_n = n
            self.block = blk if blk is not None else o.g.read(o.order, 16)
            self.to, self.fresh = None, False
        self.quiet = time.time() if now is None else now

    def _own_keys(self, now):
        """an order the player gave with the game's own keys (his COMM menu, its Alt keys), taken once the menu has
        closed and only when new (see the top). True: nothing is to be written now, he is showing a target, or has
        just shown it: his squad may already have the new order"""
        o = self.o
        if getattr(o, 'sent_n', 0) != self.sent_n:     # keys of the bridge since the last look (the wheel's, ours,
            self._typed(now)                            # co-op's, with or without their done()): ours, not his
        is_open = o.u8(o.comm)
        blk = o.g.read(o.order, 16)
        code, flags = struct.unpack_from('<2H', blk)
        if self.block is None:                          # (a first look: what is there is no order of his)
            self.block = blk
        if is_open:                                     # the menu is open: whom for (the game clears it on closing;
            if flags & (ONE | ALL):                     # closed between the two reads: what was seen stands)
                self.to = o.u16(o.comm + 1) if flags & ONE else 0
            self.fresh = self.fresh or not code
            return bool(flags & ASKS)
        new = blk[:2] + blk[4:] != self.block[:2] + self.block[4:]     # (the flags left out: cleared on closing)
        if not code or not (new or self.fresh):         # nothing chosen (or the same order again, too fast to be seen)
            self.block, self.to, self.fresh = blk, None, False
            return
        if code in AIM and blk[8:12] == self.block[8:12] and o.g.read(o.order + PICKED, 4) == bytes(4):
            return                                      # (waiting for the target he shows, or given up)
        to = self.to or 0
        self.block, self.to, self.fresh = blk, None, False
        if code == STATUS:
            return
        tx, ty, par = struct.unpack_from('<3H', blk, 8)
        order = TACTIC.get(par) if code == 0x0A else OWN.get(code, KEEP if code in KEPT else None)
        self.quiet = now
        self.log('strict orders: your own keys, order %#x (%d) for %s: %s' % (
            code, par, 'squadmate entity %d' % to if to else 'the squad',
            'the order kept stands' if order == KEEP else 'kept in force' if order is not None else 'the game\'s own way'))
        if order != KEEP:
            self._set(order, to, tx, ty, now, tx if order == ATTACK else 0)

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
        # (nothing kept is written while he shows a target: "follow me" was put back over "Move here..." within a tenth
        # of a second, "Copy that.", and nobody went: 24/12/2026)
        showing = self._own_keys(now)
        if self.lead or self.pace:
            self._behind(now)
        if not self.want or showing:
            return
        # The game is taking an order in: it puts squadmates in groups of their own, joins them again... Nothing is
        # written meanwhile (a precaution: the game failed once, a second after an order, in a session of 33 orders
        # in three minutes; not known to be these writes' doing, and not seen again on the rig).
        early = bool(self.quiet_s) and now - self.quiet < self.quiet_s
        if early and not (self.soon and now - self.quiet >= SOON):
            return
        g = o.g
        me = self.me()
        groups = {}                                     # group -> the squadmates of it that were given an order
        hm = self.human()
        mates = set(e for k, e, p in self._mates())
        for e in list(self.want):
            rec = o.master + 0x25 * e
            b = o.u8(rec + 0x21) if o.u8(rec) else 0
            if not b or e == hm or e not in mates:
                del self.want[e]                        # (gone: dead, flown out; or a person plays him now)
                continue
            groups.setdefault(o.u8(o.ai + 0x14E * b + 6), []).append(e)
        for gi, ents in groups.items():
            a = o.groups + 0x170 * gi
            # (not one of the game's groups: the byte read is no group's number while the game moves a squadmate
            # from one to another, and "its record" would then be in the AI records that follow the groups; not on
            # the player's side: never touched)
            if gi >= self.ngroups or o.u8(a + 7) != 1:
                continue
            w = self.want[ents[0]]
            ents = [e for e in ents if self.want[e][0] == w[0]]      # (a group has one state: the first one's order)
            st, fol = o.u8(a + 0xCB), o.u16(a + 0xA9)
            if early and not self._taken(a, st, w):
                continue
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
            elif w[0] == HOLD and w[11]:
                # "hold position": where the group stands. Its point is the middle of its squadmates now that the
                # game has taken the order in; then only the state and the point are written: nothing typed, nobody
                # told to follow for a moment, a squadmate a little apart left where he is
                ents = [e for e in ents if self.want[e][11] and self.want[e][1] == w[1]]
                if w[1] is None:
                    at = [struct.unpack('<2i', g.read(o.master + 0x25 * e + 0xF, 8)) for e in ents]
                    pt = (int(round(sum(p[0] for p in at) / 65536.0 / len(at))), int(round(sum(p[1] for p in at) / 65536.0 / len(at))))
                    for e in ents:
                        self.want[e][1] = pt
                    self.log('strict orders: group %d holds where it stands, (%d, %d)' % (gi, pt[0], pt[1]))
                pt = w[1]
                self.kick.pop(gi, None)
                if st != STAY or struct.unpack('<2H', g.read(a + 0xDA, 4)) != tuple(pt):
                    g.write(a + 0xDA, struct.pack('<2H', *pt))
                    g.write(a + 0xCB, bytes([STAY]))    # (the state first: never "formation, following nobody",
                    g.write(a + 0xA9, bytes(2))         # even for the instant between two writes)
                    self._trace(now, gi, '"stay" at (%d, %d)' % tuple(pt), st, fol)
            elif w[0] == HOLD:
                pt = w[1]
                ents = [e for e in ents if not self.want[e][11] and self.want[e][1] == pt and self.want[e][4] == w[4]]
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
                        if self.straight:
                            self._straight(gi, a, pt, w[3], cx, cy, now)
                        if math.hypot(cx - w[9], cy - w[10]) > 1.0:
                            for e in ents:
                                self.want[e][8:11] = [max(w[8], now), cx, cy]
                        elif now - w[8] > 4.0 and now - w[3] > 6.0 and w[7] < AGAIN and now - self.quiet > AFTER:
                            self._go(ents, w, hm, now, 'standing still short of the point (%d, %d)' % pt)
                        continue
                    for e in ents:
                        self.want[e][4] = False
                        self.stand.pop(e, None)
                    self.leaps.pop(gi, None)
                # Left behind (see the top): "follow me" for a moment, then the point again
                if self.kick.get(gi, 0.0) > now:
                    if st != FORMATION or fol != me:
                        g.write(a + 0xA9, struct.pack('<H', me))
                        g.write(a + 0xCB, bytes([FORMATION]))
                    continue
                if st != STAY or struct.unpack('<2H', g.read(a + 0xDA, 4)) != tuple(pt):
                    g.write(a + 0xDA, struct.pack('<2H', *pt))
                    g.write(a + 0xCB, bytes([STAY]))    # (the state first: never "formation, following nobody",
                    g.write(a + 0xA9, bytes(2))         # even for the instant between two writes)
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
                elif left and now - w[3] > FIRST_S and w[5] < KICKS and now - w[6] > KICK_GAP and not self._near(me, pt):
                    # (the player far from the point: following him would walk them away from it)
                    if w[7] < AGAIN and now - self.quiet > AFTER:
                        for e in ents:
                            self.stand.pop(e, None)
                        self._go(ents, w, hm, now, '%d of group %d left standing short of the point (%d, %d), the player far from it' % (
                            left, gi, pt[0], pt[1]))
                elif left and now - w[3] > FIRST_S and w[5] < KICKS and now - w[6] > KICK_GAP:
                    times = w[5] + 1
                    for e in ents:
                        self.want[e][5:7] = [times, now]
                        self.stand.pop(e, None)
                    self.kick[gi] = now + KICK_S
                    self.log('strict orders: %d of group %d left standing short of the point (%d, %d): "follow me" for a moment, then the point again' % (
                        left, gi, pt[0], pt[1]))

    def _taken(self, a, st, w):
        """whether the game's record of the group shows the order just given, a point to walk to: its own "go to"
        there (its destination +0x91 is the point), or the "hold position" typed for it (state 4; its handler
        writes both as it takes the order, 0x2555F5). Anything else waits for QUIET."""
        if w[0] != HOLD or w[11]:
            return False
        if w[4]:
            return st == 1 and struct.unpack('<2H', self.o.g.read(a + 0x91, 4)) == w[1]
        return st == STAY

    def _near(self, me, pt):
        """the player within KICK_NEAR of the point: "follow me" for a moment sets the squad going towards it, not
        back to him far away (mission 5, 12/12/2026: the squad 11 units from its point walked back 135 to the player)"""
        try:
            x, y = struct.unpack('<2i', self.o.g.read(self.o.master + 0x25 * me + 0xF, 8))
        except Exception:
            return False
        return math.hypot(x / 65536.0 - pt[0], y / 65536.0 - pt[1]) <= KICK_NEAR

    def _straight(self, gi, a, pt, given, cx, cy, now):
        """A far point walked to on the game's own "go to nav point" (state 1): the group's place put LEAP squares
        ahead of its squadmates (cx, cy: their middle) on the straight line from where they set off, again as they
        come within LEAP_AGAIN of it; the last time LEAP_END short of the point (see the top). Only while the
        group's order is that "go to" (slot 0 kind 0x20, moving to a point +0x37 2), its destination the point
        (+0x91: our order, not a fight's), its route found (+0x99 0) and no region holds it (+0x120)."""
        o, g = self.o, self.o.g
        lp = self.leaps.get(gi)
        if lp is None or lp['pt'] != pt or lp['given'] != given:
            if abs(pt[0] - cx) + abs(pt[1] - cy) < LEAP_MIN:
                self.leaps[gi] = {'pt': pt, 'given': given, 'off': True}
                return
            lp = self.leaps[gi] = {'pt': pt, 'given': given, 'off': False, 'from': (cx, cy), 'calm': None,
                                   'last': None, 'end': False, 'n': 0}
        if lp['off']:
            return
        rec = g.read(a, 0x124)
        gx, gy = struct.unpack_from('<2H', rec, 0x12)
        if lp['end']:
            # (the last place given: done, unless a fight put the group's place back on them meanwhile, far from it)
            if (abs(gx - lp['last'][0]) + abs(gy - lp['last'][1]) <= 4 or abs(pt[0] - cx) + abs(pt[1] - cy) < LEAP_MIN):
                return
            lp['end'], lp['last'] = False, None
        if not (rec[0x24] == 0x20 and rec[0x37] == 2 and rec[0xCB] == 1 and rec[0x99] == 0 and rec[0x120] == 0
                and struct.unpack_from('<2H', rec, 0x91) == tuple(pt)):
            lp['calm'] = None
            return
        if lp['calm'] is None:
            lp['calm'] = now
        if now - lp['calm'] < (LEAP_CALM if lp['n'] or not self.soon else 0.0):
            return
        if lp['last'] is not None and abs(cx - gx) + abs(cy - gy) > LEAP_AGAIN:
            return
        bx, by = lp['from']
        dx, dy = pt[0] - bx, pt[1] - by
        n = math.hypot(dx, dy)
        if n < 1.0:
            return
        ux, uy = dx / n, dy / n
        along = max(0.0, min(n, (cx - bx) * ux + (cy - by) * uy))
        px, py = bx + ux * along, by + uy * along
        per = abs(ux) + abs(uy)                         # squares |dx| + |dy| per unit along the line
        if abs(pt[0] - px) + abs(pt[1] - py) <= LEAP + LEAP_END:
            k, lp['end'] = max(0.0, (n - along) - LEAP_END / per), True
        else:
            k = LEAP / per
        tx, ty = int(round(px + ux * k)), int(round(py + uy * k))
        path = struct.unpack_from('<I', rec, 0x95)[0]
        if not path:
            return
        self._put(a, rec, path, tx, ty)
        lp['last'] = (tx, ty)
        lp['n'] += 1
        if lp['n'] == 1 or lp['end']:
            self.log('strict orders: group %d on a straight way to (%d, %d): its place put at (%d, %d)%s' % (
                gi, pt[0], pt[1], tx, ty, ', the last time (%d before)' % (lp['n'] - 1) if lp['end'] else ''))

    def _walked(self, me):
        """his way, a point each unit he walks: where the squad's place can be put (ground he stood on)"""
        x, y = (v / 65536.0 for v in struct.unpack('<2i', self.o.g.read(self.o.master + 0x25 * me + 0xF, 8)))
        d = math.hypot(x - self.trail[-1][0], y - self.trail[-1][1]) if self.trail else 0.0
        if d > 6.0:                                     # (put elsewhere at once: not a way walked)
            self.trail = []
        if not self.trail or d >= 1.0:
            self.trail.append((x, y))
            del self.trail[:-40]

    def _behind(self, now):
        """The squadmates who follow him (their group in state 8 after him, by his order or as the mission began):
        from far behind, their group's place near him (_lead) and their own pace up (squad_pace)"""
        o, g = self.o, self.o.g
        me = self.me()
        self._walked(me)
        x, y = self.trail[-1]
        hm, groups, late = self.human(), {}, set()
        for k, e, p in self._mates():
            b = o.u8(o.master + 0x25 * e + 0x21) if o.u8(o.master + 0x25 * e) else 0
            if b and e != hm:
                groups.setdefault(o.u8(o.ai + 0x14E * b + 6), []).append((e, b))
        for gi, es in groups.items():
            a = o.groups + 0x170 * gi
            if not 0 < gi < self.ngroups or o.u8(a + 7) != 1:
                continue
            rec = g.read(a, 0x170)
            if rec[0xCB] != FORMATION or struct.unpack_from('<H', rec, 0xA9)[0] != me:
                continue
            if any(e in self.want and self.want[e][0] != FOLLOW for e, b in es):     # (told to go elsewhere: the game
                continue                                                             # is about to take it in)
            fight = rec[0x90] == 1                      # (engaged: they fight where they like, unless very far from him)
            on, off = (PACE_FIGHT, PACE_FIGHT - 3.0) if fight else (PACE_ON, PACE_OFF)
            at = [tuple(v / 65536.0 for v in struct.unpack('<2i', g.read(o.master + 0x25 * e + 0xF, 8))) for e, b in es]
            climb = [o.u8(o.ai + 0x14E * b + 0x116) for e, b in es]
            for (e, b), p, c in zip(es, at, climb):
                if not c and math.hypot(p[0] - x, p[1] - y) > (off if e in self.late else on):
                    late.add(e)
            if self.lead and not fight and not any(climb):            # (one of them climbs a cliff: let him finish)
                self._lead(gi, a, rec, x, y, sum(p[0] for p in at) / len(at), sum(p[1] for p in at) / len(at), now,
                           min(math.hypot(p[0] - x, p[1] - y) for p in at))
        self.late = late
        if self.pace:
            self.pace.step(late)

    def _lead(self, gi, a, rec, x, y, cx, cy, now, near=1e9):
        """Following him (x, y) from far (cx, cy: their middle): the group's place put on his own way, LEAD_BACK units
        behind him, and its destination on him, so that the squadmates run straight there instead of in short
        stretches. The game moves the destination by itself only once he is half their distance from it (0x2569E4),
        and puts the place back on them each time (0x2573C0): here first, after a third of it. The place never 2
        squares or less from the destination: an arrival for the game, which then lets the squad walk the rest at
        leisure (0x256D50). near: how far the nearest of them is."""
        d = math.hypot(cx - x, cy - y)
        # (its order "go to" him, its route found, no region holds it)
        if d < LEAD_FROM or not (rec[0x24] == 0x20 and rec[0x37] == 2 and rec[0x99] == 0 and rec[0x120] == 0
                                 and rec[0x157] == 0 and rec[0x167] == 0):
            return
        n = self.leads.get(gi)
        if n is None or now - n[0] > 5.0:
            n = self.leads[gi] = [now, (cx, cy), now, 0.0, 0, -1e9]    # last look, where they were, since when, off until, times, last put
        if now - n[0] > 3.0:                            # (the game paused or a menu open: no time spent stuck)
            n[2] = now
        n[0] = now
        if math.hypot(cx - n[1][0], cy - n[1][1]) > 1.0:
            n[1], n[2] = (cx, cy), now
        if now < n[3]:
            n[2] = now
            return
        path = struct.unpack_from('<I', rec, 0x95)[0]
        if not path:
            return
        if now - n[2] > LEAD_STUCK:                     # (no way to it, it seems: back to the game's own)
            n[2], n[3] = now, now + LEAD_OFF
            if near >= LEAD_FROM:                       # (one stuck, another at his side: that one is not sent back)
                self._put(a, rec, path, int(cx), int(cy))
            self.log('strict orders: group %d no nearer you for %d s: its way left to the game' % (gi, LEAD_STUCK))
            return
        spot = next((p for p in reversed(self.trail) if math.hypot(p[0] - x, p[1] - y) >= LEAD_BACK), None)
        if spot is None or math.hypot(spot[0] - cx, spot[1] - cy) < 4.0:
            return
        gx, gy = struct.unpack_from('<2H', rec, 0x12)
        dx, dy = struct.unpack_from('<2H', rec, 0x91)
        back = math.hypot(gx - cx, gy - cy) < 3.0       # (the game put it back on them)
        if not back and (now - n[5] < 1.0 or math.hypot(dx - x, dy - y) < min(4.0, 0.35 * d)):
            return
        n[4], n[5] = n[4] + 1, now
        self._put(a, rec, path, int(spot[0]), int(spot[1]), (int(x), int(y)))
        if n[4] == 1:
            self.log('strict orders: group %d far behind you: its place put near you, (%d, %d)' % (gi, spot[0], spot[1]))

    def _put(self, a, rec, path, tx, ty, to=None):
        """the group's place put at (tx, ty), its route found again from there (rec: its record, as just read);
        to: its destination too, the order's and its own"""
        g = self.o.g
        if to:
            g.write(a + 0x27, struct.pack('<2H', *to))
            g.write(a + 0x91, struct.pack('<2H', *to))
        g.write(path, bytes(1))                         # (its route found again from the new place, to the point)
        g.write(a + 0x16, struct.pack('<2i', tx << 16, ty << 16))
        g.write(a + 0x12, struct.pack('<2H', tx, ty))
        g.write(path, bytes(1))
        g.write(a + 0x9A, bytes([max(0, rec[0x11] - rec[0x9B])]))   # (one step at once: the squadmates told their places)

    def _go(self, ents, w, hm, now, why):
        """the game's own "go to nav point" typed for a point to walk to (to the entire squad when all of them have
        that point, else to the first of ents); never for "hold position" """
        o = self.o
        pt = w[1]
        if w[11] or pt is None:
            return
        mates = self._mates()
        same = [e for k, e, p in mates if e != hm and e in self.want and self.want[e][0] == HOLD and self.want[e][1] == pt
                and not self.want[e][11]]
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
