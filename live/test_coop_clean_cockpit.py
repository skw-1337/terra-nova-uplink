# Offline check of coop_guest.py's cockpit without the host's damage (no game, no port): ck_majority on three of the
# host's screens, each with the game's damage drawn at another place (noise dots, a moved rectangle, rows shifted by
# 2 pixels in a band): the clean HUD comes back where two of them agree; fewer than three screens: the screen as it
# is. (Damage that stays at one place over the three is not removed: the clean cockpit, ck_clean, is the first way.)
# python live/test_coop_clean_cockpit.py
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import coop_guest as cg

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


rng = np.random.default_rng(7)
clean = rng.integers(0, 256, (400, 320), dtype=np.uint8)


def damaged(seed, clean=clean):
    r = np.random.default_rng(seed)
    a = clean.copy()
    ys, xs = r.integers(0, 400, 100), r.integers(0, 320, 100)
    a[ys, xs] = r.integers(0, 256, 100)                     # noise dots
    y, x = 200 + 45 * (seed % 4), int(r.integers(0, 260))   # (each moment its own place)
    a[y:y + 20, x:x + 40] = clean[y - 30:y - 10, x + 10:x + 50]   # a rectangle moved
    y0 = (97 * seed) % 360
    rows = slice(y0, y0 + 40, 2)
    a[rows, 2:] = clean[rows, :-2]                           # every other row of a band shifted by 2
    return a


gu = cg.Guest.__new__(cg.Guest)
gu.ck_samples = [damaged(1), damaged(2)]
now = damaged(4)
check(gu.ck_majority(now) is now, 'two screens only: the screen as it is')
gu.ck_samples.append(damaged(3))
out = gu.ck_majority(now)
bad_before = float((now != clean).mean())
bad_after = float((out != clean).mean())
check(bad_after < bad_before / 3, 'damage left: %.2f %% of the pixels (was %.2f %%)' % (100 * bad_after, 100 * bad_before))
gu.ck_samples = [clean.copy(), clean.copy(), clean.copy()]
check((gu.ck_majority(now) == clean).all(), 'three whole screens: all of it clean')


# The host's live readouts with the clean cockpit (CK_LIVE): the mission's clock (outside the 3D window and CLEAR's
# boxes) changed between two whole pictures; the host hurt: the clean copy, but the clock as his live screen has it
# (it stayed at the last whole picture's time, 13/12/2026); his damage elsewhere still left out; whole again: his
# screen as it is. cockpit() with stubs (no game, no port, no thread).
class Mem:
    def read(self, addr, n):
        return bytes(n)                                    # (no regions: REG_HOME; BIG_MAP 0)


class Sock:
    def __init__(self):
        self.sent = []

    def sendto(self, pk, to):
        self.sent.append(pk)


WIN = (40, 40, 240, 200)                                   # the 3D window (x0, y0, w, h)
CLOCK_BOX = (60, 252, 92, 262)                             # (x0, y0, x1, y1): outside it and outside CLEAR


def font(ch):
    r = np.random.default_rng(ord(ch))
    return r.integers(0, 2, (10, 5), dtype=np.uint8) * (0x30 + ord(ch) % 7)


def with_clock(a, text):
    a = a.copy()
    x0, y0, x1, y1 = CLOCK_BOX
    a[y0:y1, x0:x1] = 3
    for k, ch in enumerate(text):
        a[y0:y1, x0 + 2 + 6 * k:x0 + 7 + 6 * k] = font(ch)
    return a


base = np.kron(rng.integers(0, 256, (50, 40), dtype=np.uint8), np.ones((8, 8), np.uint8))   # (small once squeezed)
base[base == 0x84] = 0x85                                  # (no message line at the bottom)
alpha = np.full((400, 320), 255, np.uint8)
cg.GCK_THREAD = False
cg.host_entity = lambda g, p: 1
whole = [True]


def guest():
    g = cg.Guest.__new__(cg.Guest)
    g.state, g.gck_spec, g.ck_src, g.taken_t, g.remote = cg.OK, False, None, 0.0, False
    g.pal_ok = bytes([63] * 768)
    g.frames, g.ck_clean, g.ck_live, g.ck_samples, g.gpn_last = {}, {}, {}, [], {}
    g.ck_sample_t = 0.0
    g.ind, g.ind_at, g.pid_addr = False, None, 0
    g.g, g.s = Mem(), Sock()
    g.health = lambda me: (100, 100) if whole[0] else (40, 100)
    g.armour = lambda me: 50 if whole[0] else 10
    g.armour_max = lambda me: 50
    return g


def shot(g, screen):
    g.hud_src = lambda: (screen, alpha.copy(), WIN, bytes(768))
    n = len(g.s.sent)
    g.cockpit()
    check(len(g.s.sent) == n + 1, 'a cockpit picture sent')
    pk = g.s.sent[-1]
    return np.frombuffer(cg.zlib.decompress(pk[11 + 768:])[:400 * 320 * 2], np.uint8).reshape(400, 320, 2)[:, :, 0]


def box(a):
    x0, y0, x1, y1 = CLOCK_BOX
    return a[y0:y1, x0:x1]


def noisy(seed, text):
    a = with_clock(damaged(seed, base), text)
    a[a == 0x84] = 0x85
    return a


for live_on in (True, False):
    cg.CK_LIVE = live_on
    gu = guest()
    whole[0] = True
    shot(gu, with_clock(base, '01:54'))
    clean2 = with_clock(base, '01:55')
    shot(gu, clean2)
    if live_on:
        check(len(gu.ck_live) == 1 and gu.ck_live[next(iter(gu.ck_live))].sum() > 0,
              'the clock learnt as live between two whole pictures')
    whole[0] = False
    gu.ck_samples = [noisy(1, '02:07'), noisy(2, '02:07'), noisy(3, '02:07')]
    hurt = noisy(4, '02:07')
    x0, y0, x1, y1 = CLOCK_BOX
    hurt[y0 + 2, x0 + 3:x0 + 20] = 0xEE                    # (his damage over the clock in this one screen)
    out = shot(gu, hurt)
    if live_on:
        check((box(out) == box(with_clock(base, '02:07'))).all(), 'host hurt: the clock live (02:07)')
        keep = gu.ck_outside(gu.ck_grow(gu.ck_live[next(iter(gu.ck_live))]), gu.regions(), *WIN)
        rest = gu.ck_outside(~keep, gu.regions(), *WIN)
        check((out[rest] == clean2[rest]).all(), 'host hurt: outside the readouts, the clean picture (no damage)')
        check(int(keep.sum()) < 2000, 'the live part kept small (%d pixels)' % int(keep.sum()))
        whole[0] = True
        out = shot(gu, with_clock(base, '02:09'))
        check((box(out) == box(with_clock(base, '02:09'))).all(), 'whole again: his screen as it is')
        # a whole step with most of the screen changed is not a readout
        before = gu.ck_live[next(iter(gu.ck_live))].sum()
        shot(gu, with_clock(np.kron(rng.integers(0, 0x80, (50, 40), dtype=np.uint8), np.ones((8, 8), np.uint8)), '02:11'))
        check(gu.ck_live[next(iter(gu.ck_live))].sum() == before, 'a whole screen changed: not counted as live')
    else:
        check((box(out) == box(clean2)).all(), 'TN_COOP_CK_LIVE=0: the clock of the last whole picture, as before')
cg.CK_LIVE = True

# One cockpit picture only while whole (the host hurt before the second, 00:05 on 13/12/2026): the clock learnt from
# the looks at his screen each CK_LIVE_GAP s (ck_sample -> ck_learn), so it is live once he is hurt
gu = guest()
whole[0] = True
shot(gu, with_clock(base, '00:03'))
check(not gu.ck_live, 'one whole picture: nothing learnt from the pictures alone')
for t, text in ((100.0, '00:04'), (101.0, '00:05'), (101.5, '00:05'), (102.0, '00:06')):
    gu.hud_src = lambda s=with_clock(base, text): (s, alpha.copy(), WIN, bytes(768))
    gu.ck_sample(t)
check(len(gu.ck_live) == 1, 'the clock learnt from the looks while whole')
whole[0] = False
gu.ck_samples = [noisy(1, '00:09'), noisy(2, '00:09'), noisy(3, '00:09')]
out = shot(gu, noisy(4, '00:09'))
check((box(out) == box(with_clock(base, '00:09'))).all(), 'hurt after one picture: the clock live (00:09)')
key = next(iter(gu.ck_live))
rest = gu.ck_outside(~gu.ck_outside(gu.ck_grow(gu.ck_live[key]), gu.regions(), *WIN), gu.regions(), *WIN)
check((out[rest] == with_clock(base, '00:03')[rest]).all(), 'outside the readouts: the clean picture')

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
