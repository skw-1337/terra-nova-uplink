# Co-op: how the host's game and bridge keep up, one line every 10 s in the host's log (12/12/2026). Reported: "when I
# stand still it is smoother; when I move, the host's whole game lags, enemies included". Nothing measured the host's
# game then. This line says it: the game's pictures a second (its HD code's picture counter, 0x46613C), the game's
# clock in ms per real second (under ~1000: DOSBox could not keep up, the game itself runs slow), the bridge loop's
# work (mean / max ms, the waits left out) and guest.step's share of it, and whether the guest walked meanwhile. Two
# sessions then compare standing and walking directly. Reads two words a tick: no cost to the game.
# TN_COOP_PERF=0: no line.
import os, time

ON = os.environ.get('TN_COOP_PERF') != '0'
EVERY = 10.0


class CoopPerf:
    def __init__(self, log=print):
        self.log, self.on = log, ON
        self.t0 = None
        self.reset()

    def reset(self):
        self.loops = self.loop_sum = self.loop_max = 0.0
        self.steps = self.step_sum = self.step_max = 0.0
        self.walk = 0                       # ticks with his move keys down

    def loop(self, dt):
        self.loops += 1
        self.loop_sum += dt
        self.loop_max = max(self.loop_max, dt)

    def step(self, dt, walking=False):
        self.steps += 1
        self.step_sum += dt
        self.step_max = max(self.step_max, dt)
        self.walk += 1 if walking else 0

    def tick(self, copies, clock):
        """each bridge tick with a guest: copies = the game's picture counter, clock = its clock (ms)"""
        if not self.on:
            return
        now = time.perf_counter()
        if self.t0 is None:
            self.t0, self.c0, self.k0 = now, copies, clock
            return
        dt = now - self.t0
        if dt < EVERY:
            return
        pics = ((copies - self.c0) & 0xffffffff) / dt
        ms = ((clock - self.k0) & 0xffffffff) / dt
        if ms > 5000:                       # (a new mission: the clock started again)
            ms = -1
        self.log('coop perf: game %.1f pictures a second, game clock %s ms a second; bridge loop %.2f ms (max %.1f) '
                 'over %d ticks, guest.step %.2f ms (max %.1f); guest walking %d%% of the time' % (
                     pics, '%d' % ms if ms >= 0 else '?', 1000 * self.loop_sum / max(1, self.loops),
                     1000 * self.loop_max, self.loops, 1000 * self.step_sum / max(1, self.steps), 1000 * self.step_max,
                     round(100 * self.walk / max(1, self.steps))))
        self.t0, self.c0, self.k0 = now, copies, clock
        self.reset()
