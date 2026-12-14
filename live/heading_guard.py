# A turn of the mouse written into the game and lost (14/12/2026: "rarely, with no input, the view moves a few pixels
# by itself and stays", host and guest). Both bridges turn a suit by reading its heading (the entity's +0x1B) and
# writing it back turned (live_bridge.py 'M' for the host, coop_guest.py step for the guest), from another process. The
# game writes that word too, every step: a write of ours landing between its load and its store is lost, the game
# stores back what it loaded, while our window already drew the turn (own_look.gd, coop_feel.gd).
# HeadingGuard does the read-then-write and keeps watching the word a few game frames: if it then holds one of the
# values it held since the watch began (the game took a write back) and no new turn came, the loss is logged
# ("heading write lost", at most a line every EVERY_S, the rest counted) and, TN_VIEW_HEADING_RETRY on (as it comes),
# the wanted value is written again, once. Only a value the word held within KEEP_FRAMES game frames of now (KEEP_S
# without a clock) is a write taken back: the game stores back what it loaded in the same step; an older one (the game
# set the word itself, to a value it happened to hold before) is logged, not written again. A retry is watched in its
# turn, once: lost again, logged, never written a third time. A value the watch never saw (the game turned the suit
# itself: a turn key, a new mission) ends the watch, nothing done. TN_VIEW_HEADING_RETRY=0 and TN_VIEW_LOST_LOG=0: the
# plain read-then-write of before.
#
# Game frames: the clock both bridges give (A_CLOCK, EN 0x446AE8 / FR 0x446B98) is the game's clock in MILLISECONDS,
# moved on by the frame's dt once a frame, at its start; not a count of frames. A frame here is a change of that clock
# seen by the guard (each turn and step reads it): self.fr counts them, and a value's age and the watch's length are
# counted in those changes. (A bridge step that misses a whole frame counts one change for two: the watch is then a
# little longer; KEEP_S ends it anyway.)
#
# Hitch frames (audit of 14/12/2026): when a frame's dt is over 0.1 s (and the suit's state over 2), the game's substep
# 0x2814E4 writes the heading many times DURING the frame, values between the one it loaded at the frame's start (H0)
# and its result (H1), then H1 at the end. A step in the middle can see one of those in-between values: in the watch's
# values it would read as a write taken back (a false "written again"); not in them, it would end the watch, and the
# real store of H1 at the frame's end (over any write of ours during the substep: H1 was computed from H0) would go
# unseen. So a step never decides on a value seen within one clock value only: the mismatch is kept pending, and
# decided at a step after the clock has changed (a new frame: the end-of-frame value), if it is still there; the same
# clock: looked at again next step, the watch kept (PEND_S with the clock stopped: decided). Without a clock: decided
# at once, as before.
# A turn reading the word while a frame of the game is under way: if the clock has not changed since our last watched
# write, the word not that write, and the value read is one of the watch's (taken back, or an in-between value through
# one): the turn is based on the value WE last wrote (want = last written + turn), the watch kept, nothing logged or
# counted (it may be an in-between value; a real store-back made good that way is not in the log's rate). Whatever the game then stores at the frame's end, the next frame's step sees it and
# writes again the last value wanted. Every write is an absolute value (the last one wanted, or the word read + this
# turn), never a difference added twice: no turn is ever doubled. A value the watch never saw, or a clock that moved on
# since our last write: read as the game's (the loss decided at once, as before).
import os
import time

LOG_ON = os.environ.get('TN_VIEW_LOST_LOG') != '0'
RETRY_ON = os.environ.get('TN_VIEW_HEADING_RETRY') != '0'
KEEP_FRAMES = 3                       # game frames (changes of its ms clock seen) a write stays watched...
KEEP_S = 0.25                         # ... and at most this long (and this long without a clock)
PEND_S = 1.0                          # a mismatch pending this long with the clock stopped (a pause): decided
MAX_VALS = 16
EVERY_S = 2.0


def sdiff(a, b):
    """a - b on the 16-bit circle"""
    return ((a - b + 0x8000) & 0xffff) - 0x8000


class HeadingGuard:
    def __init__(self, name, read, write, clock=None, log=print, now=time.time, log_on=None, retry=None):
        self.name = name
        self.read, self.write, self.clock, self.log, self.now = read, write, clock, log, now
        self.log_on = LOG_ON if log_on is None else log_on
        self.retry = RETRY_ON if retry is None else retry
        self.addr = None
        # the word's values since the watch began: as read, then each one written, [value, frame, time, again]: the
        # frame (self.fr, None without a clock) and time of when it was last the word's (written, or replaced by the
        # next write); again False: the word back to it is a retry lost (not written again)
        self.vals = []
        self.c_last, self.fr = None, 0        # the clock last read; the changes of it seen (game frames)
        self.fr_w, self.t0 = None, 0.0        # the frame and time of our last watched write
        self.pend, self.pend_t = None, 0.0    # (frame, value) a mismatch was first seen with (and time): decided in a later frame if unchanged
        self.writes = self.lost = self.retried = 0
        self.log_t, self.held = -1e9, 0

    def _clk(self):
        try:
            return self.clock() if self.clock else None
        except Exception:
            return None

    def _tick(self):
        """the clock read: a change of it is a game frame (self.fr). The frame now, None without a clock"""
        c = self._clk()
        if c is None:
            return None
        if c != self.c_last:
            if self.c_last is not None:
                self.fr += 1
            self.c_last = c
        return self.fr

    def _recent(self, ent, f, t):
        """the value ent was the word's within KEEP_FRAMES game frames of now (KEEP_S without a clock)"""
        if f is not None and ent[1] is not None:
            return f - ent[1] <= KEEP_FRAMES
        return t - ent[2] <= KEEP_S

    def _find(self, got):
        """the latest of the watch's earlier values that is got, or None"""
        for ent in reversed(self.vals[:-1]):
            if ent[0] == got:
                return ent
        return None

    def _lost(self, ent, f):
        """the word went back to ent, one of the watch's earlier values: logged; the turn to write again (0: none)"""
        got, want = ent[0], self.vals[-1][0]
        diff = sdiff(want, got)
        self.lost += 1
        t = self.now()
        recent = self._recent(ent, f, t)
        again = self.retry and ent[3] and recent and diff != 0
        if again:
            self.retried += 1
        if self.log_on:
            if t - self.log_t >= EVERY_S:
                why = '' if again or not self.retry else \
                    ', not written again (%s)' % ('a retry' if not ent[3] else 'an older value')
                self.log('heading write lost (%s: want %d, got %d, %+d; rate %d of %d writes%s%s%s)' % (
                    self.name, want, got, diff, self.lost, self.writes, ', written again' if again else '', why,
                    ', %d more since the last line' % self.held if self.held else ''))
                self.log_t, self.held = t, 0
            else:
                self.held += 1
        return diff if again else 0

    def _ent(self, v, f, again=True):
        return [v, f, self.now(), again]

    def turn(self, addr, turn):
        """the word at addr turned by turn (read, then written): the value written"""
        f = self._tick()
        cur = self.read(addr)
        if not (self.log_on or self.retry):
            want = (cur + turn) & 0xffff
            self.write(addr, want)
            return want
        base = cur
        extra = 0
        if self.addr == addr and self.vals and cur != self.vals[-1][0]:
            ent = self._find(cur)
            if (self.retry and f is not None and f == self.fr_w and ent is not None
                    and self._recent(ent, f, self.now())):
                base = self.vals[-1][0]             # (our last write's frame not over: based on it, the watch kept)
            else:
                extra = self._lost(ent, f) if ent is not None else 0
                self.vals = []                      # (taken back, or turned by the game itself: watched afresh)
        self.pend = None
        if self.addr != addr or not self.vals:
            self.vals = [self._ent(cur, f)]
        else:
            self.vals[-1][1:3] = [f, self.now()]    # (the word's until now)
            for v in self.vals:                     # (a new turn of his: a loss now also drops this turn,
                v[3] = True                         #  so every value watched may be written again)
        want = (base + extra + turn) & 0xffff
        self.write(addr, want)
        self.writes += 1
        self.vals.append(self._ent(want, f))
        del self.vals[:-MAX_VALS]
        self.addr, self.fr_w, self.t0 = addr, f, self.now()
        return want

    def step(self, ok=True):
        """every bridge step, before its new turns: a write the game took back seen (and written again, once).
        ok False: the suit is not in use any more, the watch ends"""
        if not self.vals:
            return
        if not ok:
            self.vals, self.pend = [], None
            return
        f = self._tick()
        got = self.read(self.addr)
        want = self.vals[-1][0]
        if got == want:
            self.pend = None
            if (f is not None and self.fr_w is not None and f - self.fr_w >= KEEP_FRAMES) \
                    or self.now() - self.t0 > KEEP_S:
                self.vals = []                      # (the game's frames since kept it: done)
            return
        if f is not None:
            if self.pend is None or self.pend[1] != got:
                self.pend, self.pend_t = (f, got), self.now()  # (seen in this frame only, or a new value since: maybe
                return                              #  a hitch frame's in-between value; decided in a later frame, if
                                                    #  the same value is still there)
            if self.pend[0] == f and self.now() - self.pend_t <= PEND_S:
                return
        self.pend = None
        ent = self._find(got)
        if ent is not None:
            d = self._lost(ent, f)
            if d:
                again = (got + d) & 0xffff
                self.write(self.addr, again)
                self.writes += 1
                # (the retry watched in its turn, once: lost again, logged and left)
                self.vals = [self._ent(got, f, False), self._ent(again, f)]
                self.fr_w, self.t0 = f, self.now()
                return
        self.vals = []
