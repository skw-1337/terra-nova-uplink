# Offline check of the view's small drifts of 14/12/2026 ("rarely, with no input, the view moves a few pixels by itself
# and stays", host and guest), bridge side (no game, no port, nothing written):
#  1. heading_guard.py: the turns written into a suit's heading by read-then-write, the game storing back the value it
#     loaded before our write (the write lost): logged ("heading write lost"), and written again once; several turns
#     lost together; a loss seen by the next turn; the game turning the suit itself (no log, nothing written); the
#     watch's end. TN_VIEW_HEADING_RETRY off: logged, not written again; both gates off: the plain read-then-write.
#     A game of 70 steps a second and a mouse of 1000 Hz, the store racing our writes: the heading ends where the turns
#     add up to, with the fix; not without. The game setting the word back to a watched value older than KEEP_FRAMES
#     frames: logged, not written again. A retry lost in its turn: logged, never written a third time. The clock is
#     A_CLOCK's ms: a store-back on the next frame written again; a hitch frame's in-between values not taken for
#     losses, its end-of-frame loss written again, once; no turn doubled.
#  2. coop_guest.py (the real Guest.heading_guard on a fake memory): the same for the guest's suit.
#  3. look_band.py: after his turn's 80 ms, the live heading and pitch kept while the game's saved camera stays within its
#     dead band; a bigger difference (a shake) back to the saved one, logged as such ("left the dead band"), then held
#     again once the shake is over if his heading and pitch did not change; the window's end logged ("own look: window
#     closed"); TN_VIEW_DEADBAND_HOLD off: the saved camera right after the window, as before.
#  4. live_bridge.py, its own code run on a fake memory (handle_input, the cursor's and the view's lines of the main
#     loop): the watch's step before a new 'M' turn; the view sent after the window through look_band, with the saved
#     camera read before.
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
    """the game's heading word, its clock (in ms, as A_CLOCK: + the frame's dt once a frame), and its own step: load,
    then store (our write between them: lost)"""
    def __init__(self, v=0x4000):
        self.v, self.clk, self.writes, self.reads = v, 100, [], 0

    def frame(self, dt=15):
        self.clk += dt

    def read(self, a):
        self.reads += 1
        return self.v

    def write(self, a, v):
        self.writes.append(v)
        self.v = v


T = [0.0]
ADDR = 0x1234


def frames(w, gd, n=1, steps=1):
    """n game frames of ~15 ms, the bridge's step run steps times in each"""
    for _ in range(n):
        w.frame()
        for _ in range(steps):
            gd.step()


def guard(w, **k):
    lines = []
    gd = heading_guard.HeadingGuard('test', w.read, w.write, clock=lambda: w.clk, log=lines.append, now=lambda: T[0], **k)
    return gd, lines


# 1a. a lone turn lost: the game had loaded the word before our write, and stores it back
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
loaded = w.v
gd.turn(ADDR, 12)
w.v = loaded                                                 # (the game's store: our write gone)
gd.step()
check(w.v == 0x4000 and not lines, '... seen in the frame of the store: pending, nothing decided yet')
frames(w, gd)                                                # (the next frame: the game stores the same again)
check(w.v == 0x4000 + 12, 'a turn of 12 the game took back: written again (0x%04x)' % w.v)
check(len(lines) == 1 and 'heading write lost' in lines[0] and 'want %d' % (0x4000 + 12) in lines[0]
      and 'got %d' % 0x4000 in lines[0] and 'written again' in lines[0] and 'rate 1 of 1' in lines[0], 'logged: %r' % lines)
frames(w, gd, heading_guard.KEEP_FRAMES)
check(not gd.vals and len(w.writes) == 2, '... once: nothing more (%d writes)' % len(w.writes))

# 1b. retry off: logged, nothing written again
w = Word()
gd, lines = guard(w, log_on=True, retry=False)
gd.turn(ADDR, 12)
w.v = 0x4000
frames(w, gd, 2)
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
w.v = 0x4000
frames(w, gd, 2)
check(w.v == 0x4000 + 48, 'three turns lost together: 48 written again (%+d)' % (w.v - 0x4000))

# 1e. a loss seen by the next turn (no step between): that turn carries it; in the same frame as our write, based on
# our last write, not logged (it may be a hitch frame's in-between value); a frame later, decided and logged
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
gd.turn(ADDR, 12)
check(w.v == 0x4000 + 24 and not lines, 'a loss seen by the next turn, same frame: 12 + 12 (%+d), not logged' % (w.v - 0x4000))
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000; w.frame()
gd.turn(ADDR, 12)
check(w.v == 0x4000 + 24 and len(lines) == 1, 'a loss seen by the next turn, a frame on: 12 + 12 (%+d), logged' % (w.v - 0x4000))

# 1f. the game turning the suit itself (a turn key): a value the watch never saw, nothing written or logged
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = (0x4000 + 12 + 300) & 0xffff
frames(w, gd, 2)
check(w.v == 0x4000 + 312 and len(w.writes) == 1 and not lines and not gd.vals, 'the game\'s own turn: left alone')

# 1g. kept by the game: the watch ends after KEEP_FRAMES frames, nothing written
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
frames(w, gd, heading_guard.KEEP_FRAMES - 1, steps=3)
check(gd.vals, 'a turn the game kept: still watched after %d frames (several steps each)' % (heading_guard.KEEP_FRAMES - 1))
frames(w, gd)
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
    w.v = old
    frames(w, gd, 2)
T[0] = 3.0
old = w.v
gd.turn(ADDR, 12)
w.v = old
frames(w, gd, 2)
check(len(lines) == 2 and '9 more since the last line' in lines[1], 'rate-limited: 2 lines for 11 losses (%r)' % lines[-1:])

# 1k. the game sets the word back to a value the watch saw more than KEEP_FRAMES frames ago: logged, not written again
T[0] = 100.0
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)                                            # (0x4000 the word's until now: written over at clock 100)
for i in range(6):                                           # a turn every frame, each kept: the watch goes on
    w.frame()
    gd.turn(ADDR, 12)
w.v = 0x4000                                                 # (the game: 0x4000 again, 7 frames on)
frames(w, gd, 2)
check(w.v == 0x4000 and len(w.writes) == 7, 'back to a value watched %d frames ago: not written again (0x%04x)' % (8, w.v))
check(len(lines) == 1 and 'heading write lost' in lines[0] and 'not written again (an older value)' in lines[0],
      '... logged: %r' % lines)
check(not gd.vals, '... and the watch ended')
w = Word()                                                   # (the same, without a clock: KEEP_S)
gd, lines = guard(w, log_on=True, retry=True)
gd.clock = None
gd.turn(ADDR, 12)
T[0] += heading_guard.KEEP_S + 0.05
gd.turn(ADDR, 12)
w.v = 0x4000
gd.step()
check(w.v == 0x4000 and len(lines) == 1 and 'an older value' in lines[0], 'without a clock: older than KEEP_S, not written again')
w = Word()                                                   # (... and within it: written again)
gd, lines = guard(w, log_on=True, retry=True)
gd.clock = None
gd.turn(ADDR, 12)
T[0] += 0.01
gd.turn(ADDR, 12)
w.v = 0x4000 + 12
T[0] += 0.01
gd.step()
check(w.v == 0x4000 + 24 and 'written again' in lines[0], 'without a clock, within KEEP_S: written again')

# 1l. a retry lost in its turn: watched once, logged, not written a third time
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
frames(w, gd, 2)                                             # (written again: 0x400C)
check(w.v == 0x4000 + 12 and gd.vals and gd.vals[-1][0] == 0x4000 + 12, 'the retry written, and watched')
T[0] += 3.0                                                  # (past the log's rate limit)
w.v = 0x4000                                                 # (lost again)
frames(w, gd, 2)
check(w.v == 0x4000 and len(w.writes) == 2 and gd.lost == 2 and gd.retried == 1 and gd.writes == 2,
      'the retry lost too: not written again (%d writes, %d lost, %d retried)' % (len(w.writes), gd.lost, gd.retried))
check(len(lines) == 2 and 'not written again (a retry)' in lines[1], '... logged: %r' % lines[1:])
check(not gd.vals, '... and the watch ended')
w = Word()                                                   # (a new turn of his after the retry: watched as ever)
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
frames(w, gd, 2)
w.frame()
gd.turn(ADDR, 12)                                            # (0x4018)
w.v = 0x4000 + 12                                            # (that one lost: back to the retry's value)
frames(w, gd, 2)
check(w.v == 0x4000 + 24 and gd.retried == 2, 'a new turn after the retry, lost: written again (0x%04x)' % w.v)
w = Word()                                                   # (a new turn after the retry, lost back to the RETRY's base)
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.v = 0x4000
frames(w, gd, 2)                                             # (retry: 0x400C)
w.frame()
gd.turn(ADDR, 12)                                            # (0x4018)
w.v = 0x4000                                                 # (lost back to 0x4000: his new turn must not be dropped)
frames(w, gd, 2)
check(w.v == 0x4000 + 24, 'a new turn after the retry, lost back to the old value: both turns written again (0x%04x)' % w.v)


# 1m. the clock in ms (A_CLOCK): a store-back seen a frame after our write (15 ms on) is a write taken back, written again
# (before the audit of 14/12/2026 the ms were counted as frames: 'an older value', never written again)
w = Word()
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)                                            # (clock 100)
w.frame(); w.v = 0x4000                                      # (the next frame: the game stores back what it loaded)
gd.step(); gd.step()
frames(w, gd, 1, steps=2)
check(w.v == 0x4000 + 12 and gd.retried == 1, 'a store-back seen on the next frame: written again (0x%04x)' % w.v)
check(len(lines) == 1 and 'written again' in lines[0] and 'older' not in lines[0], '... logged: %r' % lines)
frames(w, gd, heading_guard.KEEP_FRAMES + 1, steps=3)
check(w.v == 0x4000 + 12 and len(w.writes) == 2 and not gd.vals, '... once, then the watch over (%d writes)' % len(w.writes))

# 1n. a hitch frame (dt > 0.1 s: the game's substep 0x2814E4 writes the heading many times during the frame, values
# between H0 and H1, then H1 at its end; H1 computed from H0, loaded at the frame's start, over any write of ours made
# during it). Several bridge steps (and a turn) in the middle: no false 'written again' on the in-between values (one
# of them a value the watch holds, others not), the real loss at the frame's end logged and written again, once, and
# no turn doubled. (A turn reading an in-between value the watch never saw takes it for the game's own turn, as a
# turn key's: not covered, heading_guard.py)
A0 = 0x4000
w = Word(A0)
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)                                            # W1 = A0 + 12, kept by the game's next frames
frames(w, gd, 1, steps=2)
w.frame(130)                                                 # the hitch frame starts: H0 = W1 loaded, H1 = W1
H1 = A0 + 12
gd.step()
gd.turn(ADDR, 12)                                            # W2 = A0 + 24, written during the substep
mid = [A0, A0 + 5, A0 + 9, A0]                               # (in-between values: A0 one the watch holds)
for i, v in enumerate(mid):
    w.v = v
    gd.step(); gd.step()
    if i == 0:
        gd.turn(ADDR, 12)                                    # a turn of his reading an in-between value: W3 = A0 + 36
        w.v = v
check(not lines and gd.lost == 0 and gd.vals, 'hitch frame, in-between values (%s): nothing decided, the watch kept'
      % ', '.join('0x%04x' % v for v in mid))
check(w.writes == [A0 + 12, A0 + 24, A0 + 36], '... and no write but his turns (%s)' % [hex(v) for v in w.writes])
w.v = H1                                                     # the frame's end: H1, our writes of the frame lost
gd.step(); gd.step()
check(not lines, '... the end-of-frame value seen in the same frame: still pending')
frames(w, gd, 1, steps=2)                                    # the next frame (the game keeps H1)
check(w.v == A0 + 36 and gd.retried == 1 and len(lines) == 1 and 'written again' in lines[0]
      and 'got %d' % H1 in lines[0], 'the real loss after the frame: logged and written again (0x%04x, %r)' % (w.v, lines))
frames(w, gd, heading_guard.KEEP_FRAMES + 1, steps=3)
check(w.v == A0 + 36 and w.writes == [A0 + 12, A0 + 24, A0 + 36, A0 + 36] and not gd.vals,
      '... once, every turn there once: +36 for 12 + 12 + 12 (%s)' % [hex(v) for v in w.writes])
# a turn after a frame of the game turned it itself (a value the watch never saw, the clock moved on): the game's
w = Word(A0)
gd, lines = guard(w, log_on=True, retry=True)
gd.turn(ADDR, 12)
w.frame(); w.v = A0 + 12 + 40                                # (a turn key: +40)
gd.turn(ADDR, 12)
check(w.v == A0 + 64 and not lines, 'the game\'s own turn read by a turn: his turn added to it (%+d)' % (w.v - A0))


# 1o. two hitch frames in a row (laptop's case): a new in-between value each frame is not decided on, only the
# same value seen again in a later frame
w = Word(100)
gd, lines = guard(w, log_on=True, retry=True)
for _ in range(3):
    gd.turn(ADDR, 12)                                        # (112, 124, 136 in frame 0)
w.frame(130); w.v = 112
gd.step()                                                    # (frame 1, mid-substep: 112 pending)
w.frame(130); w.v = 124
gd.step()                                                    # (frame 2, mid-substep again: 124, a new value: pending)
check(w.v == 124 and not lines and len(w.writes) == 3, 'two hitch frames: no decision on a new in-between value (%r)' % lines)
w.frame(15)
gd.step()                                                    # (frame 3: still 124, the frame-2 substep's final store: a real loss)
check(w.v == 136 and len(lines) == 1 and 'written again' in lines[0], 'then the real store-back: written again once (%r)' % lines)

# 1j. a race: game steps of 1/70 s with a load and a store 2 ms apart; 1000 Hz mouse counts, each a read-then-write at
# its own time; the bridge's step every 5 ms; the clock in ms, as A_CLOCK. The heading should end at the sum of the turns
def race(retry, seed=3, seconds=20, tick_at_load=False):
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
            if tick_at_load:
                w.clk += 14                                  # (the game: dt added at the frame's start)
        elif kind == 'store':
            w.v = loaded
            if not tick_at_load:
                w.clk += 14
        elif kind == 'turn':
            d = rng.choice((12, -12, 24))
            total += d
            gd.turn(ADDR, d)
        else:
            gd.step()
    for _ in range(4):
        T[0] += 0.01; w.clk += 14
        gd.step()
    return heading_guard.sdiff(w.v, total & 0xffff), gd.lost, lines


off, lost_off, _ = race(False)
on, lost_on, lines_on = race(True)
check(lost_off > 10 and off != 0, 'race, retry off: %d writes lost, the heading off by %+d units' % (lost_off, off))
check(lost_on > 10 and on == 0, 'race, retry on: %d writes lost and written again, the heading where it should be (%+d)' % (lost_on, on))
check(len(lines_on) <= 12, '... logged at most a line every 2 s (%d lines)' % len(lines_on))
on, lost_on, _ = race(True, tick_at_load=True)
check(on == 0, 'race, the ms clock moved on at the frame\'s start: the heading where it should be (%+d, %d logged lost:'
      ' the rest made good by a turn of the same frame)'
      % (on, lost_on))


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
GCLK = [7000]
gd.log, gd.log_on, gd.retry, gd.clock = glines.append, True, True, (lambda: GCLK[0])
check(gu.heading_guard() is gd, 'Guest.heading_guard: one guard for the guest')
gd.turn(A, 600)
gu.g.write(A, struct.pack('<H', 0x2000))
for _ in range(2):
    GCLK[0] += 15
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
check(b.live(False, (HW, PW), (HW - 12, PW - 8)), 'the shake over, back within the band, his view unchanged: held again')
check(len(lines) == 1 and 'left the dead band' in lines[0] and 'window closed' not in lines[0],
      'the shake\'s step logged as such, not as the window closing: %r' % lines)
T[0] += 3.0
check(not b.live(False, (HW, PW), (HW - 0x300, PW)) and len(lines) == 2 and 'left the dead band' in lines[1], 'a second shake: the same')
check(not b.live(False, (HW + 40, PW), (HW + 40 - 12, PW - 8)), '... the suit turned by the game meanwhile: the saved camera, not held')
b, lines = band(True)
b.live(True, (HW, PW), (HW - 12, PW - 8))
check(not b.live(False, (HW, PW), (HW - 0x300, PW)) and len(lines) == 1 and 'window closed' in lines[0],
      'a shake as the window closes: logged as the window closing (%r)' % lines)
check(not b.live(False, (HW, PW), (HW - 12, PW - 8)), '... and not held after (nothing was held)')
b, lines = band(True)
b.live(True, (HW, PW), (HW - 12, PW - 8))
b.live(False, (HW, PW), (HW - 12, PW - 8))
b.live(False, (HW, PW), (HW - 0x300, PW))
b.reset()
check(not b.live(False, (HW, PW), (HW - 12, PW - 8)), 'reset (not his own look a while): nothing held again')
b, lines = band(True)
check(not b.live(False, (HW, PW), (HW - 3, PW)), 'never turned: the saved camera, as before')
b.live(True, (HW, PW), None)
check(not b.live(False, (HW, PW), None), 'the saved camera not this view\'s (None): the game\'s own, as before')
# (no check across 0: the game's own dead band is a plain 16-bit subtraction, no wrap, look_band's on the circle; both
# send the live view near 0xFFFF / 0x0000, harmless, but the band there is not the game's: not asserted)
b, lines = band(False)
check(b.live(True, (HW, PW), (HW - 12, PW - 8)), 'TN_VIEW_DEADBAND_HOLD off: the live view within the 80 ms')
check(not b.live(False, (HW, PW), (HW - 12, PW - 8)), '... and the saved camera right after, as before')
check(len(lines) == 1 and 'window closed, drawn view steps by (-12, -8)' in lines[0], 'the step logged: %r' % lines)
b, lines = band(False, log_on=False)
b.live(True, (HW, PW), (HW - 12, PW - 8))
b.live(False, (HW, PW), (HW - 12, PW - 8))
check(not lines, 'TN_VIEW_BAND_LOG off: nothing logged')

# 4. live_bridge.py: its own code (it cannot be imported: it attaches to the game at once and loops), run on a fake memory
import ast, math, textwrap, time  # noqa: E402
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
tree = ast.parse(src)


def top(*names):
    """the module's top-level statements defining (or importing) these names, in their order"""
    out = []
    for n in tree.body:
        if isinstance(n, ast.FunctionDef) and n.name in names:
            out.append(n)
        elif isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id in names for t in n.targets):
            out.append(n)
        elif isinstance(n, ast.Import) and any(a.name in names for a in n.names):
            out.append(n)
    return out


bridge_nodes = top('heading_guard', 'cap_garde', 'look_band', 'bande_regard', 'regard', 'suit_en_jeu', 'handle_input')
check(len(bridge_nodes) == 7, 'live_bridge.py: handle_input, its guard and band found (%d)' % len(bridge_nodes))


class Rx:
    def __init__(self):
        self.q = []

    def recvfrom(self, n):
        if not self.q:
            raise BlockingIOError
        return self.q.pop(0), None


A_MASTER, A_PID, MOI = 0x200000, 0x100000, 5
E = A_MASTER + MOI * 0x25
mem = Mem()
writes = []


class G:
    def read(self, a, n):
        return mem.read(a, n)

    def write(self, a, data):
        if a == E + 0x1B:
            writes.append(struct.unpack('<H', data)[0])
        mem.write(a, data)


ns = {'struct': struct, 'time': time, 'math': math, 'g': G(), 'rx': Rx(), 'guest': None, 'DEMO': None, 'demo': {},
      'A_MASTER': A_MASTER, 'A_PID': A_PID, 'SENS_X': 12, 'SENS_Y': 8, 'A_PITCH': 0x110000, 'PITCH_MIN': -0x2000,
      'PITCH_MAX': 0x2000, 'A_CLOCK': 0x120000, 'm_cur': 0x130000, 'm_warp': 0x130010, 'demo_turn': lambda e: None,
      'centre': lambda: (160, 100)}
ns['u16'] = lambda a: struct.unpack('<H', mem.read(a, 2))[0]
ns['s16'] = lambda a: struct.unpack('<h', mem.read(a, 2))[0]
ns['d32'] = lambda a: struct.unpack('<I', mem.read(a, 4))[0]
exec(compile(ast.Module(body=bridge_nodes, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
blines = []
ns['cap_garde'].log, ns['cap_garde'].log_on, ns['cap_garde'].retry = blines.append, True, True
ns['bande_regard'].log, ns['bande_regard'].log_on, ns['bande_regard'].hold = blines.append, True, True
mem.write(A_PID + 2, struct.pack('<H', MOI))
mem.write(E, b'\x01\x01')                                   # (a suit in use)
mem.write(E + 0x1B, struct.pack('<H', 0x4000))
mem.write(ns['A_CLOCK'], struct.pack('<I', 500))
M = b'M' + struct.pack('<hh', 1, 0)
ns['rx'].q.append(M)
ns['handle_input']()
check(writes == [0x400C], "bridge 'M' of a count: 12 units written through the guard (%s)" % [hex(v) for v in writes])
mem.write(E + 0x1B, struct.pack('<H', 0x4000))               # (the game stores back what it loaded: the turn lost)
mem.write(ns['A_CLOCK'], struct.pack('<I', 515))
ns['handle_input']()                                         # (seen in a frame: pending)
mem.write(ns['A_CLOCK'], struct.pack('<I', 530))
ns['rx'].q.append(M)
ns['handle_input']()
check(writes == [0x400C, 0x400C, 0x4018], "the next handle_input: the lost turn written again first, then the new 'M' (%s)"
      % [hex(v) for v in writes])
check(len(blines) == 1 and 'host' in blines[0] and 'written again' in blines[0], '... logged: %r' % blines)
writes.clear()
for ck in (545, 560, 575):
    mem.write(ns['A_CLOCK'], struct.pack('<I', ck))
    ns['handle_input']()                                     # (kept by the game since: nothing more)
check(not writes and not ns['cap_garde'].vals, 'kept by the game: nothing written, the watch over')
mem.write(E, b'\x00\x00')                                   # (the mission ends: no suit there)
ns['rx'].q.append(M)
ns['handle_input']()
check(not writes, "no suit in use: an 'M' writes no heading")

# the main loop's lines from the saved camera to the view sent (the loop itself never ends: those lines alone)
lines_src = src.splitlines()
i0 = next(i for i, l in enumerate(lines_src) if l.startswith('    mort = camera_mort() if vue == pid'))
i1 = next(i for i, l in enumerate(lines_src) if i > i0 and l.startswith('    cam_jeu = (x + eye[0]'))
view_code = compile(textwrap.dedent('\n'.join(lines_src[i0:i1])), 'live_bridge.py (main loop)', 'exec')
u = 2 * math.pi / 65536
A_SAVH, A_SAVP, A_HEADYAW, A_PENTE, A_DRAPEAU = 0x140000, 0x140002, 0x140004, 0x140006, 0x140008
ns.update({'camera_mort': lambda: None, 'vue': 7, 'pid': 7, 'CAM': None, 'A_SAVH': A_SAVH, 'A_SAVP': A_SAVP, 'e': E,
           'A_HEADYAW': A_HEADYAW, 'A_PENTE': A_PENTE, 'A_DRAPEAU': A_DRAPEAU, 'OWN_LOOK': True, 'PLAY': True,
           'sonde': None, 'x': 0.0, 'y': 0.0, 'z': 0.0, 'eye': (0.0, 0.0, 0.0)})
mem.write(E, b'\x01\x01')
mem.write(E + 0x1B, struct.pack('<H', 0x4000))
mem.write(ns['A_PITCH'], struct.pack('<h', 0x100))
mem.write(A_DRAPEAU, b'\x02')                                # (no ground slope added)
ns['regard']['tot'] = (0, 0)


def view(window, savh, savp):
    """the main loop's view lines run once: the heading sent (units)"""
    mem.write(A_SAVH, struct.pack('<H', savh))
    mem.write(A_SAVP, struct.pack('<H', savp))
    ns['regard']['t'] = time.time() - (0.0 if window else 1.0)
    ns.update({'head': 0x4000 * u, 'pitch': -0x100 * u})
    exec(view_code, ns)
    return round(ns['cam'][3] / u) & 0xffff


blines.clear()
check(view(True, 0x4000 - 12, 0x100 - 8) == 0x4000, 'bridge view, within the 80 ms: the live heading')
check(view(False, 0x4000 - 12, 0x100 - 8) == 0x4000,
      'after them, the saved camera read 12 units off: still the live heading (look_band given the saved camera)')
check(view(False, 0x4000 - 0x300, 0x100) == 0x4000 - 0x300, '... a shake: the saved camera')
check(len(blines) == 1 and 'left the dead band' in blines[0], '... logged: %r' % blines)
ns['vue'] = 9                                                # (another view: the drone's)
view(False, 0x4000 - 12, 0x100 - 8)
ns['vue'] = 7
check(view(False, 0x4000 - 12, 0x100 - 8) == 0x4000 - 12, 'another view in between: nothing held over (the saved camera)')

# Uplink's 'F', twice a second and right after the turn of the same picture: with a crosshair of its own (1 the dot, 2 none)
# the mouse is not free, and the turn goes on: the view sent then stepped back to the game's last picture (24/12/2026)
ns['curseur'] = {'libre': 0.0, 'kind': 0}
for f, what, live in ((b'F\x01\x01', 'the dot', True), (b'F\x01\x02', 'no crosshair', True), (b'F\x00\x00', "the game's own crosshair", True),
                      (b'F\x01\x00', 'the mouse free', False), (b'F\x01', 'the mouse free (an older window)', False)):
    ns['bande_regard'].reset()
    mem.write(A_SAVH, struct.pack('<H', 0x4000 - 0x300))     # (the game's last picture, 4 degrees behind the turn)
    mem.write(A_SAVP, struct.pack('<H', 0x100))
    ns['regard']['t'] = 0.0
    ns['rx'].q += [M, f]
    ns['handle_input']()
    ns.update({'head': 0x4000 * u, 'pitch': -0x100 * u})
    exec(view_code, ns)
    sent = round(ns['cam'][3] / u) & 0xffff
    check(sent == (0x4000 if live else 0x4000 - 0x300), "a turn, then 'F' (%s): %s sent (%04X)"
          % (what, 'the live heading' if live else "the game's last picture", sent))

print('%s (%d failed)' % ('all passed' if not fails else 'FAILED', fails))
sys.exit(1 if fails else 0)
