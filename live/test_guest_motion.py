# Offline replay of the co-op guest's view of his own walk (13/12/2026), nothing of the game or Steam started:
#   python live/test_guest_motion.py [-v]
# The game's pictures as the hidden rig recorded them (testdata/guest_motion_pictures.txt: when each picture came, its
# clock, the guest's suit) go through
#  - the bridge's loop, with the work a tick took in the real session of 12/12/2026 (testdata/guest_motion_perf_1212.txt:
#    the mean and the worst of each 10 s, the worst once a 10 s), its tick as before (1 / HZ after the work) or on the
#    beat (bridge_beat.next_due), and the views to the online guest 40 a second (bridge_beat.ViewPace, as before / on the
#    beat): each view the last picture the bridge read;
#  - the host's window, which hands them to Steam once a frame of its own (144 or 60 a second), Steam one way (the
#    real session's ping, 4 to 9 ms the round trip), the guest's window (144 a second: coop_net.gd one frame, his viewer
#    the next);
#  - his view as coop_feel.gd and viewer.gd place it (_clock: the delay from the views' lateness; _state_clock, _cam_target,
#    _cam_settle, _cam_a, amax: a Python copy of those few lines, said so where they are).
# Measured on his frames while he walks: frames with his view standing still (under 30 % of his suit's speed), the
# spread of his view's speed frame to frame, steps back. And the bridge's ticks a second, the pictures it read, the
# views' spacing. The bridge's part is the real code (bridge_beat.py); his window's is a copy (viewer.gd changes: here
# too). Since the review of 13/12/2026, section 1 runs the loop's real beat (bridge_beat.Beat) with the host's mouse
# waking it early (the replay below has no early ticks), and Feel's numbers are checked against the .gd files (its
# lines are still a copy). What this does not have: the real Steam's delays (only the ping is known), the host's window's real frames.
import bisect, math, os, random, statistics, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('guest_motion')
import bridge_beat  # noqa: E402
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

VERBOSE = '-v' in sys.argv
HZ = 120.0


def load_pictures(scale=1.0):
    pics = []
    for l in open(os.path.join(HERE, 'testdata', 'guest_motion_pictures.txt')):
        if l.startswith('#'):
            continue
        t, c, x, y = l.split()
        pics.append((float(t) * scale, int(c), float(x), float(y)))
    if scale != 1.0:                       # (a faster game: its clock steps as many times smaller)
        c0 = pics[0][1]
        pics = [(t, c0 + int(round((c - c0) * scale)), x, y) for t, c, x, y in pics]
    return pics


def load_perf():
    rows = []
    for l in open(os.path.join(HERE, 'testdata', 'guest_motion_perf_1212.txt')):
        if l.startswith('#'):
            continue
        _, pics, mean, mx, ticks, walk = l.split()
        rows.append((float(pics), float(mean), float(mx), int(ticks), int(walk)))
    return rows


def bridge(pics, perf, beat, seed, hitches=True):
    """the bridge's ticks over the pictures: [(tick start ms, the work ms)]"""
    rnd = random.Random(seed)
    end = pics[-1][0]
    ticks, t, due, w_i = [], pics[0][0], pics[0][0], 0
    bt = bridge_beat.Beat()
    win, hitch_at = -1, None
    while t < end:
        k = int((t - pics[0][0]) // 10000)
        if k != win:                       # each 10 s: a row of the real session, its worst tick somewhere in it
            win = k
            row = perf[k % len(perf)]
            hitch_at = t + rnd.uniform(0, 10000) if hitches else None
        mean, mx = row[1], row[2]
        w = mean * rnd.uniform(0.6, 1.4)
        if hitch_at is not None and t >= hitch_at:
            w, hitch_at = mx, None
        ticks.append((t, w))
        over = rnd.uniform(0.0, 1.0)       # (the wait ends on the 1 ms timer's next tick)
        done = t + w
        if beat:
            bt.started(t / 1000)
            due = bt.next(due / 1000, done / 1000, 1 / HZ, True, woke=t / 1000, beat=True) * 1000
            t = max(due, done) + over
        else:
            t = bridge_beat.next_due(0, done / 1000, 1 / HZ, True, beat=False) * 1000 + over
        w_i += 1
    return ticks


def views(pics, ticks, view_beat, hz=40.0):
    """the views that leave the bridge: [(sent ms, clock, x, y)] (each the last picture read at its tick's start)"""
    pace = bridge_beat.ViewPace(beat=view_beat)
    times = [p[0] for p in pics]
    out, read = [], set()
    for t, w in ticks:
        i = bisect.bisect_right(times, t + 0.3) - 1
        if i < 0:
            continue
        read.add(i)
        sent = t + 0.8 * w                 # (guest.step near the tick's end)
        if pace.due(hz, now=sent / 1000):
            out.append((sent, pics[i][1], pics[i][2], pics[i][3]))
    return out, len(read)


def network(vs, seed, host_fps=144.0, guest_fps=144.0, base=2.5, jitter=1.0):
    """when his viewer takes each view (ms): the host's window's next frame, Steam one way, his coop_net's next frame,
    his viewer's frame after it"""
    rnd = random.Random(seed)
    hp, gp = 1000 / host_fps, 1000 / guest_fps
    h0, g0 = rnd.uniform(0, hp), rnd.uniform(0, gp)
    out, last = [], -1e9
    for sent, c, x, y in vs:
        th = h0 + math.ceil((sent - h0) / hp) * hp
        ta = th + base + rnd.expovariate(1 / jitter)
        ta = max(ta, last)                 # (Steam keeps them in order)
        last = ta
        tg = g0 + math.ceil((ta - g0) / gp) * gp + gp
        out.append((tg, c, x, y))
    return out, g0, gp


class Feel:
    """coop_feel.gd _clock + viewer.gd _state_clock / _cam_target / _cam_settle / _cam_a / amax (copied, position only)"""
    DELAY_WINDOW, DELAY_MARGIN, DELAY_MIN, DELAY_MAX = 1500, 3.0, 6.0, 120.0
    DELAY_UP, DELAY_DOWN, LEAD_STEPS, LEAD_MAX = 0.04, 0.02, 1.5, 45.0
    LEAD_WALK_STEPS, LEAD_WALK_MAX = 1.0, 20.0
    CLOCK_DRIFT, PAUSE_MS = 0.1, 150.0

    def __init__(self):
        self.last_clock, self.last_state_t = -1, -1
        self.need, self.steps = [], []
        self.delay, self.lead, self.step_med, self.clock_set = 30.0, 0.0, 0.0, False
        self.clk_last, self.clk_off, self.clk_last_t = -1, math.inf, -1
        self.state_due, self.state_new = 0.0, False
        self.cam_from = self.cam_to = None
        self.cam_t0, self.cam_due, self.cam_lead = 0.0, 0.0, True
        self.walking = False

    def amax(self, span):
        if not self.clock_set or span < 0.5 * self.step_med:
            return 1.0
        l = self.lead
        if self.walking:
            l = min(l, min(self.LEAD_WALK_STEPS * self.step_med, self.LEAD_WALK_MAX))
        return 1.0 + min(l / max(span, 1.0), 1.0)

    def cam_a(self, nowf):
        return min(max((nowf - self.cam_t0) / max(self.cam_due - self.cam_t0, 1.0), 0.0),
                   self.amax(self.cam_due - self.cam_t0) if self.cam_lead else 1.0)

    def at(self, nowf):
        a = self.cam_a(nowf)
        f, t = self.cam_from, self.cam_to
        return (f[0] + (t[0] - f[0]) * a, f[1] + (t[1] - f[1]) * a)

    def clock_in(self, clock, now):                  # coop_feel.gd _clock
        if clock == self.last_clock:
            return
        step = clock - self.last_clock
        paused = self.last_clock >= 0 and self.last_state_t >= 0 and step > 0 and now - self.last_state_t - step > self.PAUSE_MS
        if paused:
            self.need, self.steps = [], []
        elif self.last_clock >= 0 and 0 < step < 250 and self.clk_off < math.inf:
            self.need.append((now, now - clock - self.clk_off + step))
            self.steps.append((now, step))
        played = min(max(now - self.last_state_t, 0), 200) if self.last_state_t >= 0 else 0
        self.last_state_t, self.last_clock = now, clock
        self.need = [e for e in self.need if now - e[0] <= self.DELAY_WINDOW]
        self.steps = [e for e in self.steps if now - e[0] <= self.DELAY_WINDOW]
        want = self.DELAY_MIN
        if self.need:
            want = max(want, max(e[1] for e in self.need) + self.DELAY_MARGIN)
        want = min(want, self.DELAY_MAX)
        self.delay = min(want, self.delay + self.DELAY_UP * played) if want > self.delay else \
            max(want, self.delay - self.DELAY_DOWN * played)
        if self.steps:
            s = sorted(e[1] for e in self.steps)
            self.step_med = s[len(s) // 2]
            self.lead = min(self.LEAD_STEPS * self.step_med, self.LEAD_MAX)
        self.clock_set = True

    def state_clock(self, clock, now):               # viewer.gd _state_clock
        self.state_new = False
        step = clock - self.clk_last
        if self.clk_last >= 0 and step == 0:
            return
        self.state_new = True
        ok = self.clk_last >= 0 and 0 < step < 250
        if ok and self.clk_last_t >= 0 and now - self.clk_last_t - step > self.PAUSE_MS:
            ok = False
        self.clk_last, self.clk_last_t = clock, now
        if not ok:
            self.clk_off, self.state_due = math.inf, 0.0
            return
        self.clk_off = min(self.clk_off + self.CLOCK_DRIFT, now - clock)
        self.state_due = clock + self.clk_off + self.delay

    def view(self, clock, p, nowf):
        now = int(nowf)
        self.clock_in(clock, now)
        self.state_clock(clock, now)
        if self.cam_to is None:
            self.cam_from = self.cam_to = p
            self.cam_t0, self.cam_due = nowf, nowf + 1
            return
        if p == self.cam_to:                         # _cam_settle
            if not self.cam_lead or self.state_due <= 0 or not self.state_new:
                return
            a = self.cam_a(nowf)
            self.cam_lead = False
            if a <= 1.0:
                return
            self.cam_from = self.at(nowf)
            self.cam_t0, self.cam_due = nowf, max(self.state_due, nowf + 1.0)
            return
        if math.dist(p, self.cam_to) >= 4.0:          # (SMOOTH_JUMP: taken at once)
            self.cam_from = self.cam_to = p
            self.cam_t0, self.cam_due, self.cam_lead = nowf, nowf + 1.0, True
            return
        if self.state_due > 0:
            self.cam_from = self.at(nowf)
        self.cam_to, self.cam_t0 = p, nowf
        self.cam_due = max(self.state_due, nowf + 1.0) if self.state_due > 0 else nowf + 33.0
        self.cam_lead = True


def guest(arrivals, g0, gp, pics):
    """his view each frame: [(frame ms, x, y, walking)], and the delay's mean"""
    feel = Feel()
    times = [p[0] for p in pics]
    speed = []                                       # his suit's speed at each picture (units / s, over 100 ms)
    for i, p in enumerate(pics):
        j = max(0, bisect.bisect_left(times, p[0] - 100))
        dt = (p[0] - pics[j][0]) / 1000
        speed.append(math.hypot(p[2] - pics[j][2], p[3] - pics[j][3]) / dt if dt > 0 else 0.0)
    out, k, delays = [], 0, []
    t = g0
    end = arrivals[-1][0]
    while t <= end:
        while k < len(arrivals) and arrivals[k][0] <= t + 1e-9:
            _, c, x, y = arrivals[k]
            feel.view(c, (x, y), t)
            k += 1
        if feel.cam_to is not None:
            i = bisect.bisect_right(times, t) - 1
            feel.walking = i >= 0 and speed[i] > 0.3   # (his move keys: while his suit goes)
            x, y = feel.at(t)
            out.append((t, x, y))
            delays.append(feel.delay)
        t += gp
    return out, statistics.mean(delays) if delays else 0.0, speed


def walk_metrics(frames, pics, speed):
    """on his frames while his suit walks steadily (not the first or last 300 ms of a walk): stood still %, the view's
    speed frame to frame (spread, as a share of his suit's), back steps %"""
    times = [p[0] for p in pics]
    steady = []
    for i, s in enumerate(speed):
        steady.append(s > 1.0)
    ok = []
    for i in range(1, len(frames)):
        t0, x0, y0 = frames[i - 1]
        t1, x1, y1 = frames[i]
        # his suit's way at the time his view shows (the view is about the delay late: the picture of then)
        j = bisect.bisect_right(times, t1) - 1
        lo, hi = bisect.bisect_left(times, t1 - 600), bisect.bisect_right(times, t1 + 300)
        if j < 1 or not all(steady[lo:hi]):
            continue
        v = speed[j]
        a = pics[min(j + 3, len(pics) - 1)]
        b = pics[max(j - 3, 0)]
        d = (a[2] - b[2], a[3] - b[3])
        n = math.hypot(*d) or 1.0
        along = ((x1 - x0) * d[0] + (y1 - y0) * d[1]) / n / ((t1 - t0) / 1000)
        ok.append(along / v)
    if not ok:
        return None
    return {'frames': len(ok), 'still': 100 * sum(1 for r in ok if r < 0.3) / len(ok),
            'spread': statistics.pstdev(ok), 'back': 100 * sum(1 for r in ok if r < 0) / len(ok),
            'worst': max(ok)}


def run(scale=1.0, host_fps=144.0, seeds=range(6), hitches=True, label=''):
    pics = load_pictures(scale)
    perf = load_perf()
    res = {}
    for name, beat in (('before', False), ('beat', True)):
        acc = {'tps': [], 'read': [], 'gap_sd': [], 'gap_off': [], 'still': [], 'spread': [], 'back': [], 'delay': []}
        for sd in seeds:
            ticks = bridge(pics, perf, beat, sd, hitches)
            vs, nread = views(pics, ticks, beat)
            span = (pics[-1][0] - pics[0][0]) / 1000
            acc['tps'].append(len(ticks) / span)
            acc['read'].append(100 * nread / len(pics))
            gaps = [b[0] - a[0] for a, b in zip(vs, vs[1:])]
            acc['gap_sd'].append(statistics.pstdev(gaps))
            acc['gap_off'].append(100 * sum(1 for g in gaps if abs(g - 25.0) > 2.0) / len(gaps))
            arr, g0, gp = network(vs, 1000 + sd, host_fps=host_fps)
            frames, dl, speed = guest(arr, g0, gp, pics)
            m = walk_metrics(frames, pics, speed)
            for k in ('still', 'spread', 'back'):
                acc[k].append(m[k])
            acc['delay'].append(dl)
        res[name] = {k: statistics.mean(v) for k, v in acc.items()}
        if VERBOSE:
            r = res[name]
            print('%-28s %-6s ticks %5.1f/s  pictures read %5.1f%%  view gaps sd %4.1f ms, off 25+-2 ms %5.1f%%  | '
                  'his walk: still %4.1f%%  speed spread %.3f  back %4.1f%%  delay %5.1f ms' % (
                      label, name, r['tps'], r['read'], r['gap_sd'], r['gap_off'], r['still'], r['spread'], r['back'],
                      r['delay']))
    return res


fails = []


def check(cond, what):
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond:
        fails.append(what)


# 1. (13/12 review) the bridge's real loop logic (bridge_beat.Beat, as live_bridge.py calls it) with the host aiming:
# his window's mouse packets wake the loop early (144 a second), the game draws 95 pictures a second. Before, an early
# tick always left the due one due: ~264 full ticks a second, the same picture read twice by one tick in two. Now one
# woken within half a period of the due one is the due one. And a slow PC (7 ms of work a tick): the loop works at most
# MAX_DUTY of the time (a quarter period's least wait left it 74 %; 1 / HZ after the work, before the beat, 42 %).
def old_next_due(due, now, period, on_beat):
    """bridge_beat.next_due before the review (for the report only: the checks are on the real code)"""
    if not on_beat:
        return due
    return max(due + period, now + 0.25 * period)


def aim_loop(work_ms, inputs_hz, span_ms=20000.0, game_hz=95.0, old=False, seed=7, adapt=True):
    """the loop's ticks with his mouse packets: (ticks a second, share of ticks reading the picture the tick before
    read, share of the time working)"""
    rnd = random.Random(seed)
    P = 1 / HZ
    inputs = []
    t = rnd.uniform(0, 1000 / inputs_hz) if inputs_hz else span_ms + 1
    while t < span_ms:
        inputs.append(t)
        t += 1000 / inputs_hz * rnd.uniform(0.9, 1.1)
    beat = bridge_beat.Beat(adapt=adapt)
    t, due, on, k, ii, busy = 0.0, 0.0, True, 0, 0, 0.0
    reads, last_pic = 0, -1
    while t < span_ms:
        w = work_ms * rnd.uniform(0.7, 1.3)
        pic = int(t * game_hz / 1000)
        reads += pic == last_pic
        last_pic = pic
        k += 1
        busy += w
        done = t + w
        beat.started(t / 1000)
        if old:
            due = old_next_due(due / 1000, done / 1000, P, on) * 1000
        else:
            due = beat.next(due / 1000, done / 1000, P, on, woke=t / 1000, beat=True) * 1000
        while ii < len(inputs) and inputs[ii] <= done:
            ii += 1                         # (read by this tick)
        nxt = inputs[ii] if ii < len(inputs) else math.inf
        if nxt < due:
            t, on = max(done, nxt) + 0.05, False
        else:
            t, on = max(due, done) + rnd.uniform(0.0, 1.0), True
    return k / (span_ms / 1000), reads / k, busy / span_ms


r_old = aim_loop(2.5, 144.0, old=True)
r_new = aim_loop(2.5, 144.0)
r_still = aim_loop(2.5, 0.0)
print('      host aiming (144 mouse packets a second): ticks %.0f -> %.0f a second, the same picture read again by %.0f%% -> %.0f%% of them (still: %.0f ticks)' % (
    r_old[0], r_new[0], 100 * r_old[1], 100 * r_new[1], r_still[0]))
check(r_new[0] < 210 and r_new[0] < 0.85 * r_old[0], 'host aiming: an early tick near the due one is the due one (%.0f ticks a second, before %.0f)' % (r_new[0], r_old[0]))
check(r_new[1] < r_old[1] - 0.08, 'host aiming: fewer ticks read the picture already read (%.0f%%, before %.0f%%)' % (100 * r_new[1], 100 * r_old[1]))
check(abs(r_still[0] - HZ) < 3, 'nobody aiming: %.0f ticks a second, on the beat' % r_still[0])
slow_fix = aim_loop(7.0, 0.0, adapt=False)
slow_new = aim_loop(7.0, 0.0)
fast_new = aim_loop(2.5, 0.0)
print('      a slow PC (7 ms of work a tick): the loop works %.0f%% of the time (a quarter period\'s least wait: %.0f%%); 2.5 ms: %.0f ticks a second' % (
    100 * slow_new[2], 100 * slow_fix[2], fast_new[0]))
check(slow_new[2] <= bridge_beat.MAX_DUTY + 0.02 and slow_fix[2] > 0.7, 'a slow PC: the least wait grows with the work (%.0f%% of a core, before %.0f%%)' % (
    100 * slow_new[2], 100 * slow_fix[2]))
check(abs(fast_new[0] - HZ) < 3, 'a PC with room (2.5 ms a tick): still %.0f ticks a second' % fast_new[0])
# Feel (below) is a copy of coop_feel.gd / viewer.gd: its numbers checked against theirs (its lines are not)
_src = open(os.path.join(HERE, '..', 'scripts', 'coop_feel.gd'), encoding='utf-8').read() + \
    open(os.path.join(HERE, '..', 'scripts', 'viewer.gd'), encoding='utf-8').read()


def _const(name):
    import re
    m = re.search(r'^(?:const|var) %s := ([0-9.]+)' % name, _src, re.M)
    return float(m.group(1)) if m else None


# 2. next_due: the beat kept, woken early keeps the due tick, a slow tick or a hitch never bursts
P = 1 / HZ
check(abs(bridge_beat.next_due(1.0, 1.0025, P, True, beat=True) - (1.0 + P)) < 1e-12, 'next_due: one period after the last due')
check(bridge_beat.next_due(1.0, 0.995, P, False, beat=True) == 1.0, 'next_due: a tick woken early leaves the due one due')
d = bridge_beat.next_due(1.0, 1.050, P, True, beat=True)
check(abs(d - (1.050 + 0.25 * P)) < 1e-12, 'next_due: after a 50 ms hitch, a quarter period from its end (no burst)')
check(abs(bridge_beat.next_due(1.0, 1.0025, P, True, beat=False) - (1.0025 + P)) < 1e-12, 'next_due: TN_BRIDGE_BEAT=0 as before')

# 3. the views' pace: 40 a second, never more; on the beat every third tick
pace = bridge_beat.ViewPace(beat=True)
sent = [k for k in range(1200) if pace.due(40.0, now=k / HZ + random.Random(k).uniform(-0.0006, 0.0006))]
gaps = [b - a for a, b in zip(sent, sent[1:])]
check(len(sent) <= 401 and all(g == 3 for g in gaps[1:]), 'ViewPace: 40 a second on 120 ticks with 0.6 ms jitter: every 3rd tick (%d views)' % len(sent))
pace = bridge_beat.ViewPace(beat=True)
n = sum(1 for k in range(12000) if pace.due(40.0, now=k / 1000))
check(n <= 481, 'ViewPace: never over 40 a second on 1000 ticks a second (%d in 12 s)' % n)
pace = bridge_beat.ViewPace(beat=False)
sent = [k for k in range(1200) if pace.due(40.0, now=k / HZ + random.Random(k).uniform(-0.0006, 0.0006))]
gaps = [b - a for a, b in zip(sent, sent[1:])]
check(any(g == 4 for g in gaps), 'ViewPace: TN_COOP_VIEW_BEAT=0 as before (a jittered tick misses: 4 ticks apart now and then)')

bad = [n for n, v in (('DELAY_WINDOW', 1500), ('DELAY_MARGIN', 3.0), ('DELAY_MIN', 6.0), ('DELAY_MAX', 120.0),
                      ('DELAY_UP', 0.04), ('DELAY_DOWN', 0.02), ('LEAD_STEPS', 1.5), ('LEAD_MAX', 45.0),
                      ('LEAD_WALK_STEPS', 1.0), ('LEAD_WALK_MAX', 20.0), ('CLOCK_DRIFT', 0.1), ('clock_pause_ms', 150.0),
                      ('DELAY_PCT', 1.0)) if _const(n) != v]
check(not bad and Feel.DELAY_WINDOW == 1500 and Feel.PAUSE_MS == 150.0, 'Feel: its numbers are coop_feel.gd\'s and viewer.gd\'s %s' % (bad or ''))

# 4. the replay: the game of the rig (68 pictures a second), the same game at 95 (the real session's host) and at 200
for label, scale, hfps in (('rig game 68/s, host 144 fps', 1.0, 144.0), ('game 95/s, host 144 fps', 68 / 95, 144.0),
                           ('game 95/s, host 60 fps', 68 / 95, 60.0), ('game 200/s, host 144 fps', 68 / 200, 144.0)):
    r = run(scale, hfps, label=label)
    b, n = r['before'], r['beat']
    check(n['tps'] > 112 and b['tps'] < 100, '%s: ticks %.0f -> %.0f a second' % (label, b['tps'], n['tps']))
    check(n['read'] >= b['read'] - 0.5, '%s: pictures read %.1f%% -> %.1f%%' % (label, b['read'], n['read']))
    check(n['gap_sd'] < 0.6 * b['gap_sd'], '%s: views\' spacing sd %.1f -> %.1f ms' % (label, b['gap_sd'], n['gap_sd']))
    check(n['still'] <= b['still'] + 0.3 and n['spread'] <= b['spread'] * 1.05 and n['back'] <= b['back'] + 0.3,
          '%s: his walk not worse: still %.1f -> %.1f%%, spread %.3f -> %.3f, back %.1f -> %.1f%%' % (
              label, b['still'], n['still'], b['spread'], n['spread'], b['back'], n['back']))
    check(n['delay'] <= b['delay'] + 0.5, '%s: his view\'s delay %.1f -> %.1f ms' % (label, b['delay'], n['delay']))

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)
