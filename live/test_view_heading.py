# Offline check of the view's small drifts of 14/12/2026 ("rarely, with no input, the view moves a few pixels by itself
# and stays", host and guest), bridge side (no game, no port, nothing written):
#  1. heading_guard.py: the turns written into a suit's heading by read-then-write, the game storing back the value it
#     loaded before our write (the write lost): logged ("heading write lost"), and written again once; several turns
#     lost together; a loss seen by the next turn; the game turning the suit itself (no log, nothing written); the
#     watch's end. TN_VIEW_HEADING_RETRY off: logged, not written again; both gates off: the plain read-then-write.
#     A game of 70 steps a second and a mouse of 1000 Hz, the store racing our writes: the heading ends where the turns
#     add up to, with the fix; not without.
#  2. coop_guest.py (the real Guest.heading_guard on a fake memory): the same for the guest's suit.
#  3. look_band.py: after his turn's 80 ms, the live heading and pitch kept while the game's saved camera stays within its
#     dead band; a bigger difference (a shake) back to the saved one; the step logged ("own look: window closed");
#     TN_VIEW_DEADBAND_HOLD off: the saved camera right after the window, as before.
#  4. live_bridge.py: the 'M' turn and the view sent go through them.
#   python live/test_view_heading.py
import os, random, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('view_heading')
import coop_guest as cg
import heading_guard
import look_band
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Word:
    """the game's heading word, its clock, and its own step: load, then store (our write between them: lost)"""
    def __init__(self, v=0x4000):
        self.v, self.clk, self.writes, self.reads = v, 100, [], 0

    def read(self, a):
        self.reads += 1
        return self.v

    def write(self, a, v):
        self.writes.append(v)
        self.v = v


T = [0.0]
ADDR = 0x1234


def guard(w, **k):
    lines = []
    gd = heading_guard.HeadingGuard('test', w.read, w.write, clock=lambda: w.clk, log=lines.append, now=lambda: T[0], **k)
    return gd, lines


# 1a. a lone turn lost: the game had loaded the word before our write, and stores it back
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
loaded = w.v
gd.turn(ADDR, 12)
w.v = loaded; w.clk += 1                                     # (the game's store: our write gone)
gd.step()
check(w.v == 0x4000 + 12, 'a turn of 12 the game took back: written again (0x%04x)' % w.v)
check(len(lines) == 1 and 'heading write lost' in lines[0] and 'want %d' % (0x4000 + 12) in lines[0]
      and 'got %d' % 0x4000 in lines[0] and 'written again' in lines[0] and 'rate 1 of 1' in lines[0], 'logged: %r' % lines)
w.v = 0x4000 + 12; w.clk += 5
gd.step()
check(not gd.vals and len(w.writes) == 2, '... once: nothing more (%d writes)' % len(w.writes))

# 1b. retry off: logged, nothing written again
w = Word()
gd, lines = guard(w, log_on=True, retry=False)
gd.turn(ADDR, 12)
w.v = 0x4000; w.clk += 1
gd.step()
check(w.v == 0x4000 and len(w.writes) == 1 and len(lines) == 1 and 'written again' not in lines[0],
      'TN_VIEW_HEADING_RETRY off: logged, left as the game put it')

# 1c. both off: the plain read-then-write (one read, one write, no watch)
w = Word()
gd, lines = guard(w, log_on=False, retry=False)
gd.turn(ADDR, -24)
w.v = 0x4000; w.clk += 1
gd.step()
check(w.reads == 1 and w.writes == [0x4000 - 24] and not lines and not gd.vals, 'both gates off: the old read-then-write, nothing else')

# 1d. three turns written before the game's step, all lost: the whole turn written again
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
for t in (12, 24, 12):
    gd.turn(ADDR, t)
w.v = 0x4000; w.clk += 1
gd.step()
check(w.v == 0x4000 + 48, 'three turns lost together: 48 written again (%+d)' % (w.v - 0x4000))

# 1e. a loss seen by the next turn (no step between): that turn carries it
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
gd.turn(ADDR, 12)
check(w.v == 0x4000 + 24 and len(lines) == 1, 'a loss seen by the next turn: 12 + 12 (%+d), logged' % (w.v - 0x4000))

# 1f. the game turning the suit itself (a turn key): a value the watch never saw, nothing written or logged
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = (0x4000 + 12 + 300) & 0xffff; w.clk += 1
gd.step()
check(w.v == 0x4000 + 312 and len(w.writes) == 1 and not lines and not gd.vals, 'the game\'s own turn: left alone')

# 1g. kept by the game: the watch ends after KEEP_FRAMES frames, nothing written
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
for i in range(heading_guard.KEEP_FRAMES):
    w.clk += 1
    gd.step()
check(not gd.vals and len(w.writes) == 1 and not lines, 'a turn the game kept: watched %d frames, then let go' % heading_guard.KEEP_FRAMES)

# 1h. the suit gone (ok False): the watch ends, nothing written
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
gd.step(False)
check(not gd.vals and len(w.writes) == 1, 'the suit not in use any more: nothing written')

# 1i. the log at most a line every EVERY_S, the rest counted
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
for i in range(10):
    T[0] = i * 0.1
    old = w.v
    gd.turn(ADDR, 12)
    w.v = old; w.clk += 1
    gd.step()
T[0] = 3.0
old = w.v
gd.turn(ADDR, 12)
w.v = old; w.clk += 1
gd.step()
check(len(lines) == 2 and '9 more since the last line' in lines[1], 'rate-limited: 2 lines for 11 losses (%r)' % lines[-1:])


# 1j. a race: game steps of 1/70 s with a load and a store 2 ms apart; 1000 Hz mouse counts, each a read-then-write at
# its own time; the bridge's step every 5 ms. The heading should end at the sum of the turns
def race(retry, seed=3, seconds=20):
    rng = random.Random(seed)
    w = Word(0)
    gd, lines = guard(w, log_on=True, retry=retry)
    total, events = 0, []
    t = 0.0
    while t < seconds:
        events.append((t, 'load'))
        events.append((t + 0.002, 'store'))
        t += 1 / 70
    for i in range(int(seconds * 1000)):
        if rng.random() < 0.3:
            events.append((i / 1000 + 0.0003, 'turn'))
    for i in range(int(seconds * 200)):
        events.append((i / 200 + 0.0007, 'step'))
    events.sort()
    loaded = None
    for t, kind in events:
        T[0] = t
        if kind == 'load':
            loaded = w.v
        elif kind == 'store':
            w.v = loaded; w.clk += 1
        elif kind == 'turn':
            d = rng.choice((12, -12, 24))
            total += d
            gd.turn(ADDR, d)
        else:
            gd.step()
    for _ in range(4):
        T[0] += 0.01; w.clk += 1
        gd.step()
    return heading_guard.sdiff(w.v, total & 0xffff), gd.lost, lines


off, lost_off, _ = race(False)
on, lost_on, lines_on = race(True)
check(lost_off > 10 and off != 0, 'race, retry off: %d writes lost, the heading off by %+d units' % (lost_off, off))
check(lost_on > 10 and on == 0, 'race, retry on: %d writes lost and written again, the heading where it should be (%+d)' % (lost_on, on))
check(len(lines_on) <= 12, '... logged at most a line every 2 s (%d lines)' % len(lines_on))


# 2. the guest's suit through coop_guest.Guest
class Mem:
    def __init__(self):
        self.b = {}

    def write(self, a, data):
        for i, c in enumerate(data):
            self.b[a + i] = c

    def read(self, a, n):
        return bytes(self.b.get(a + i, 0) for i in range(n))


gu = cg.Guest.__new__(cg.Guest)
gu.g = Mem()
A = 0x300000 + 0x25 * 30 + 0x1B
gu.g.write(A, struct.pack('<H', 0x2000))
gd = gu.heading_guard()
glines = []
gd.log, gd.log_on, gd.retry, gd.clock = glines.append, True, True, (lambda: 7)
check(gu.heading_guard() is gd, 'Guest.heading_guard: one guard for the guest')
gd.turn(A, 600)
gu.g.write(A, struct.pack('<H', 0x2000))
T[0] += 1
gd.step(gd.addr == A)
check(gu.u16(A) == 0x2000 + 600 and len(glines) == 1 and 'guest' in glines[0], 'the guest\'s turn the game took back: written again (%r)' % glines)
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'coop_guest.py'), encoding='utf-8').read()
check('gd.turn(eg + 0x1B, int(turn))' in src and 'gd.step(gd.addr == eg + 0x1B)' in src, 'coop_guest.py step: the guest\'s turn goes through it')

# 3. look_band.LookBand
HW, PW = 0x4000, 0x0100


def band(hold, log_on=True):
    lines = []
    return look_band.LookBand(hold=hold, log_on=log_on, log=lines.append, now=lambda: T[0]), lines


b, lines = band(True)
check(b.live(True, (HW, PW), (HW - 12, PW - 8)), 'within the 80 ms: the live view')
check(b.live(False, (HW, PW), (HW - 12, PW - 8)), 'after: the saved camera 12 / 8 units off (the dead band): still the live view')
for _ in range(100):
    b.live(False, (HW, PW), (HW - 12, PW - 8))
check(b.live(False, (HW, PW), (HW - 12, PW - 8)) and not lines, '... for good, as long as it stays there; nothing logged')
check(not b.live(False, (HW, PW), (HW - 0x300, PW)), 'a shake (0x300): the saved camera')
check(len(lines) == 1 and '(-768, +0)' in lines[0], 'the step logged: %r' % lines)
check(not b.live(False, (HW, PW), (HW - 12, PW - 8)), 'back within the band with no turn: the saved camera (nothing held at rest)')
b, lines = band(True)
check(not b.live(False, (HW, PW), (HW - 3, PW)), 'never turned: the saved camera, as before')
b.live(True, (HW, PW), None)
check(not b.live(False, (HW, PW), None), 'the saved camera not this view\'s (None): the game\'s own, as before')
b, lines = band(True)
b.live(True, (0xFFF8, PW), (0x0004, PW))
check(b.live(False, (0xFFF8, PW), (0x0004, PW)), 'the band across 0 (0xFFF8 / 0x0004): within it')
b, lines = band(False)
check(b.live(True, (HW, PW), (HW - 12, PW - 8)), 'TN_VIEW_DEADBAND_HOLD off: the live view within the 80 ms')
check(not b.live(False, (HW, PW), (HW - 12, PW - 8)), '... and the saved camera right after, as before')
check(len(lines) == 1 and 'window closed, drawn view steps by (-12, -8)' in lines[0], 'the step logged: %r' % lines)
b, lines = band(False, log_on=False)
b.live(True, (HW, PW), (HW - 12, PW - 8))
b.live(False, (HW, PW), (HW - 12, PW - 8))
check(not lines, 'TN_VIEW_BAND_LOG off: nothing logged')

# 4. live_bridge.py
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
check('cap_garde.turn(e + 0x1B, dx * SENS_X)' in src and 'cap_garde.step(suit_en_jeu(cap_garde.addr - 0x1B))' in src,
      'live_bridge.py: his mouse\'s turn goes through heading_guard')
check('bande_regard.live(time.time() - regard[\'t\'] < 0.08' in src and 'sav = (savh, u16(A_SAVP))' in src,
      'live_bridge.py: the view sent after the window through look_band')

print('%s (%d failed)' % ('all passed' if not fails else 'FAILED', fails))
sys.exit(1 if fails else 0)
