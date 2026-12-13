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
# too). What this does not have: the real Steam's delays (only the ping is known), the host's window's real frames.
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
            due = bridge_beat.next_due(due / 1000, done / 1000, 1 / HZ, True, beat=True) * 1000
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


# 1. the real session's ticks are the work plus a period: the drift the beat removes (ticks only grow with his own keys)
perf = load_perf()
pred = [10000 / (r[1] + 1000 / HZ + 0.5) for r in perf]
near = sum(1 for p, r in zip(pred, perf) if 0.9 * p <= r[3] <= 1.6 * p)
check(near >= 0.85 * len(perf), '12/12 session: ticks in 10 s = 10 s / (work + 8.3 ms) or more (his mouse), %d of %d rows' % (
    near, len(perf)))
check(sum(1 for r in perf if r[3] < 1000 and r[0] > 85) >= 10,
      '12/12 session: the bridge read fewer times a second than the game drew (>85 pictures a second, <100 ticks)')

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
