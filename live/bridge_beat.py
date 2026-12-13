# The bridge's loop on a fixed beat, and the co-op views to the guest on that beat (13/12/2026).
#
# The loop waited 1 / HZ after its work (live_bridge.py: fin_tour = time.time() + 1 / HZ once the work was done), so a
# tick lasted the work plus 8.3 ms: the real session of 12/12/2026 (host, the guest in his suit) logged 890 to 983 ticks
# in 10 s with 2.0 to 3.1 ms of work a tick, against a game drawing 87 to 98 pictures a second: the bridge read the game
# less often than the game drew, and on a host drawing more than that (the tower, up to 200) it never went past ~95.
# And the views to an online guest (40 a second) left on those ticks: 2 or 3 ticks apart (21.6 or 32.4 ms), never 25.
# Now each tick is due one period after the one before was due (a tick woken early by a key or the mouse keeps the
# beat), never sooner than MIN_GAP of a period after the work (a slow tick, a hitch: the beat starts again from there,
# no burst), on the performance counter (time.time() is GetSystemTimeAsFileTime on Python 3.12: 15.6 ms steps on a PC
# whose timer is coarse). At 120 a second the guest's 40 views are every third tick, 25.0 ms apart.
# TN_BRIDGE_BEAT=0: the loop as before. TN_COOP_VIEW_BEAT=0: the views' pace as before.
import os
import time

BEAT = os.environ.get('TN_BRIDGE_BEAT') != '0'
VIEW_BEAT = os.environ.get('TN_COOP_VIEW_BEAT') != '0'
MIN_GAP = 0.25                      # of a period: the least wait after a tick's work
SLACK = 0.002                       # s: a view due this much early still leaves on this tick (the ticks' own jitter)

clock = time.perf_counter


def next_due(due, now, period, on_beat, beat=None):
    """when the bridge's next tick is due. due: when this tick was due; now: its work done; on_beat: it was the tick
    due (not one woken early by a packet of keys or mouse). beat False: one period after the work, as before"""
    if not (BEAT if beat is None else beat):
        return now + period
    if not on_beat:
        return due                  # (woken early: the tick due stays due)
    return max(due + period, now + MIN_GAP * period)


class ViewPace:
    """the views a second to the online guest: due() says whether a view leaves on this tick"""

    def __init__(self, beat=None):
        self.beat = VIEW_BEAT if beat is None else beat
        self.sent_t = 0.0

    def due(self, hz, now=None):
        if now is None:
            now = clock() if self.beat else time.time()
        slack = SLACK if self.beat else 0.0
        if now - self.sent_t < 1 / hz - slack:
            return False
        self.sent_t = max(self.sent_t + 1 / hz, now - 1 / hz)   # (on the beat, not the bridge's ticks)
        return True
