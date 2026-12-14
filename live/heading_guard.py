# A turn of the mouse written into the game and lost (14/12/2026: "rarely, with no input, the view moves a few pixels
# by itself and stays", host and guest). Both bridges turn a suit by reading its heading (the entity's +0x1B) and
# writing it back turned (live_bridge.py 'M' for the host, coop_guest.py step for the guest), from another process. The
# game writes that word too, every step: a write of ours landing between its load and its store is lost, the game
# stores back what it loaded, while our window already drew the turn (own_look.gd, coop_feel.gd).
# HeadingGuard does the read-then-write and keeps watching the word a few game frames: if it then holds one of the
# values it held since the watch began (the game took a write back) and no new turn came, the loss is logged
# ("heading write lost", at most a line every EVERY_S, the rest counted) and, TN_VIEW_HEADING_RETRY on (as it comes),
# the wanted value is written again, once. A value the watch never saw (the game turned the suit itself: a turn key, a
# new mission) ends the watch, nothing done. TN_VIEW_HEADING_RETRY=0 and TN_VIEW_LOST_LOG=0: the plain read-then-write
# of before.
import os
import time

LOG_ON = os.environ.get('TN_VIEW_LOST_LOG') != '0'
RETRY_ON = os.environ.get('TN_VIEW_HEADING_RETRY') != '0'
KEEP_FRAMES = 3                       # game frames a write stays watched (65 to 72 a second)...
KEEP_S = 0.25                         # ... and at least this long without a clock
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
        self.vals = []                # the word's values since the watch began: as read, then each one written
        self.clk0, self.t0 = None, 0.0
        self.writes = self.lost = self.retried = 0
        self.log_t, self.held = -1e9, 0

    def _clk(self):
        try:
            return self.clock() if self.clock else None
        except Exception:
            return None

    def _lost(self, got):
        """the word went back to got, one of the watch's earlier values: logged; the turn to write again (0: none)"""
        want = self.vals[-1]
        diff = sdiff(want, got)
        i = len(self.vals) - 1 - self.vals[::-1].index(got)
        turned = sum(abs(sdiff(b, a)) for a, b in zip(self.vals[i:], self.vals[i + 1:]))
        self.lost += 1
        again = self.retry and abs(diff) <= turned
        if again:
            self.retried += 1
        if self.log_on:
            t = self.now()
            if t - self.log_t >= EVERY_S:
                self.log('heading write lost (%s: want %d, got %d, %+d; rate %d of %d writes%s%s)' % (
                    self.name, want, got, diff, self.lost, self.writes, ', written again' if again else '',
                    ', %d more since the last line' % self.held if self.held else ''))
                self.log_t, self.held = t, 0
            else:
                self.held += 1
        return diff if again else 0

    def turn(self, addr, turn):
        """the word at addr turned by turn (read, then written): the value written"""
        cur = self.read(addr)
        if not (self.log_on or self.retry):
            want = (cur + turn) & 0xffff
            self.write(addr, want)
            return want
        extra = 0
        if self.addr == addr and self.vals and cur != self.vals[-1]:
            extra = self._lost(cur) if cur in self.vals[:-1] else 0
            self.vals = []                          # (taken back, or turned by the game itself: watched afresh)
        if self.addr != addr or not self.vals:
            self.vals = [cur]
        want = (cur + extra + turn) & 0xffff
        self.write(addr, want)
        self.writes += 1
        self.vals.append(want)
        del self.vals[:-MAX_VALS]
        self.addr, self.clk0, self.t0 = addr, self._clk(), self.now()
        return want

    def step(self, ok=True):
        """every bridge step, before its new turns: a write the game took back seen (and written again, once).
        ok False: the suit is not in use any more, the watch ends"""
        if not self.vals:
            return
        if not ok:
            self.vals = []
            return
        got = self.read(self.addr)
        want = self.vals[-1]
        if got == want:
            c = self._clk()
            frames = None if c is None or self.clk0 is None else (c - self.clk0) & 0xffffffff
            if (frames is not None and frames >= KEEP_FRAMES) or self.now() - self.t0 > KEEP_S:
                self.vals = []                      # (the game's steps since kept it: done)
            return
        if got in self.vals[:-1]:
            d = self._lost(got)
            if d:
                self.write(self.addr, (got + d) & 0xffff)
        self.vals = []
