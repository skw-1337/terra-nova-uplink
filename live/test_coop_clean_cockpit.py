# Offline check of coop_guest.py's cockpit without the host's damage (no game, no port): ck_majority on three of the
# host's screens, each with the game's damage drawn at another place (noise dots, a moved rectangle, rows shifted by
# 2 pixels in a band): the clean HUD comes back where two of them agree; fewer than three screens: the screen as it
# is. (Damage that stays at one place over the three is not removed: the clean cockpit, ck_clean, is the first way.)
# python live/test_coop_clean_cockpit.py
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_clean_cockpit')
import numpy as np
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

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
    big = 0                                                # (his map in his HUD: BIG_MAP)

    def read(self, addr, n):
        if addr == cg.BIG_MAP:
            return cg.struct.pack('<I', self.big)[:n]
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
    g.clk_t, g.clk_last, g.clk_box = 0.0, None, None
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

# The clock live between cockpit pictures (15 s, 60 s on a full link: it stepped only then, 13/12/2026 online): with a
# suit of his, the clock alone as a 'GPC' tile each time it changed (clock_tile), in the box his window takes with a
# suit (coop_hud.gd CLOCK_ZONE). The clock where each cockpit has it (measured on the host's screen: digits at 65-84,
# 253-262 on the usual one, 12-31, 250-260 on the training suit's, whose COMM, map and WEAPON panels are 8 lower), the
# 3D window down to 244 as the game's, the heat readout far right changing too; on the usual one a small live spot
# near the COMM button (not the clock: left out)
HEAT = (287, 247, 310, 262)
HOME_REG = [(17, 276, 99, 380), (118, 264, 202, 372), (217, 264, 299, 368), (33, 6, 289, 22)]
TRAIN_REG = [(17, 284, 99, 388), (118, 272, 202, 380), (209, 272, 291, 376), (33, 6, 289, 22)]
LAYOUTS = (('usual cockpit', (63, 251, 87, 264), HOME_REG, (15, 40, 295, 204), (30, 262)),
           ('training cockpit', (10, 248, 34, 262), TRAIN_REG, (12, 40, 296, 204), None))


def real(text, heat=0, a=base, at=None, spot=None, lit=0):
    a = a.copy()
    x0, y0, x1, y1 = at
    a[y0:y1, x0:x1] = 3
    for k, ch in enumerate(text):
        a[y0 + 2:y0 + 12, x0 + 2 + 4 * k:x0 + 5 + 4 * k] = font(ch)[:, :3]
    a[HEAT[1]:HEAT[3], HEAT[0]:HEAT[2]] = 0x40 + heat
    if spot:
        a[spot[1], spot[0]] = 0x70 + lit
    return a


def tiles(g, n):
    out = []
    for pk in g.s.sent[n:]:
        check(pk[:3] != b'GPN', 'no GPN from clock_tile (his panels\' tag)')
        if pk[:3] == b'GPC':
            k = pk[3]
            heads = [cg.struct.unpack_from('<4h', pk, 4 + 8 * i) for i in range(k)]
            raw = cg.zlib.decompress(pk[4 + 8 * k:])
            out.append((heads, raw, len(pk)))
    return out


hud = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'coop_hud.gd'), encoding='utf-8').read()
import re
zm = re.search(r'const CLOCK_ZONE := Rect2i\((\d+), (\d+), (\d+), (\d+)\)', hud)
zone = cg.CLOCK_AREA
check(zm is not None and tuple(int(v) for v in zm.groups()) == (zone[0], zone[1], zone[2] - zone[0], zone[3] - zone[1]),
      "coop_hud.gd's CLOCK_ZONE is the bridge's CLOCK_AREA %s" % (zone,))
check('win.intersects(Rect2(x0, y0, w, h))' in hud, "coop_hud.gd: no clock tile taken over the 3D window")
th = [None]


class Later:                                               # (GCK_THREAD: the picture squeezed and sent later)
    def __init__(self, target, daemon):
        th[0] = target

    def start(self):
        pass
for name, REAL, REG, W, SPOT in LAYOUTS:
    print('-- %s' % name)

    def R(text, heat=0, a=base, lit=0, REAL=REAL, SPOT=SPOT):
        return real(text, heat, a, REAL, SPOT, lit)

    def src(s, W=W):
        return lambda: (s, alpha.copy(), W, bytes(768))
    gu = guest()
    gu.regions = lambda REG=REG: [tuple(r) for r in REG]
    whole[0] = True
    WIN, keep_win = W, WIN
    gu.hud_src = src(R('0003'))
    gu.ck_sample(50.0)
    shot(gu, R('0003'))
    WIN = keep_win
    n = len(gu.s.sent)
    gu.clock_tile(99.0)
    check(not tiles(gu, n), 'nothing learnt yet: no clock tile')
    for t, text in ((100.0, '0004'), (101.0, '0005'), (102.0, '0006')):
        gu.hud_src = src(R(text, int(t) % 3, lit=int(t) % 2))
        gu.ck_sample(t)
    gu.ck_learn()
    gu.hud_src = src(R('0006', 2, lit=1))
    gu.ck_learn()
    gu.hud_src = src(R('0006', 1, lit=0))
    gu.ck_learn()
    gu.clk_t = 0.0
    gu.hud_src = src(R('0007', 1))
    n = len(gu.s.sent)
    gu.clock_tile(103.0)
    got = tiles(gu, n)
    check(len(got) == 1 and len(got[0][0]) == 1, 'his clock sent as one GPC tile')
    if got:
        (x, y, w, h), = got[0][0]
        check(zone[0] <= x and x + w <= zone[2] and zone[1] <= y and y + h <= zone[3],
              'its box (%d, %d, %d x %d) within the zone his window takes' % (x, y, w, h))
        check(x <= REAL[0] + 2 and x + w >= REAL[0] + 2 + 4 * 4 and y <= REAL[1] + 2 and y + h >= REAL[1] + 12,
              'all its digits in it')
        check(y >= W[1] + W[3] or x >= W[0] + W[2] or x + w <= W[0], 'clear of the 3D window')
        cb = [q for q, _, _ in cg.Guest.clear_boxes(REG)]
        check(not any(x < q[2] and q[0] < x + w and y < q[3] and q[1] < y + h for q in cb), "clear of CLEAR's boxes")
        check(x + w <= 112, 'the heat readout (far right) not in it')
        if SPOT:
            check(not (x <= SPOT[0] < x + w and y <= SPOT[1] < y + h), 'the spot near the COMM button not in it')
        check((np.frombuffer(got[0][1], np.uint8).reshape(h, w) == R('0007', 1)[y:y + h, x:x + w]).all(),
              'the tile as the host\'s screen has it')
        check(got[0][2] < 600, 'small: %d bytes' % got[0][2])
    n = len(gu.s.sent)
    gu.hud_src = src(R('0009', 1))
    gu.clock_tile(103.1)
    check(len(gu.s.sent) == n, 'not looked at again before CLOCK_CHECK s (the clock changed meanwhile)')
    gu.hud_src = src(R('0007', 1))
    gu.clock_tile(103.3)
    check(len(gu.s.sent) == n, 'the clock unchanged: nothing sent')
    gu.hud_src = src(R('0008', 2))
    gu.clock_tile(104.0)
    check(len(tiles(gu, n)) == 1, 'the next second: sent again')
    gu.g.big = 1
    gu.hud_src = src(R('0010', 2))
    n = len(gu.s.sent)
    gu.clock_tile(104.3)
    check(len(tiles(gu, n)) == 1, 'his map in his HUD (BIG_MAP): the clock still sent')
    gu.g.big = 0
    gu.hud_src = lambda: (R('0011', 2), alpha.copy(), (0, 0, 320, 400), bytes(768))
    n = len(gu.s.sent)
    gu.clock_tile(104.6)
    check(len(gu.s.sent) == n, 'his full view (G): no clock on his screen, nothing sent')
    whole[0] = False
    hurt = R('0012', a=damaged(4, base))
    hurt[REAL[1] + 3, REAL[0]:REAL[2]] = 0xEE              # (his damage over the clock in this one screen)
    gu.ck_samples = [R('0012', a=damaged(1, base))]        # (just hurt: one screen to vote with)
    gu.hud_src = src(hurt)
    n = len(gu.s.sent)
    gu.clock_tile(104.9)
    check(len(gu.s.sent) == n, 'just hurt, fewer than three screens: no clock tile (his hit not sent)')
    WIN = W
    pic = shot(gu, hurt)
    WIN = keep_win
    x0, y0, x1, y1 = REAL                                  # (the clock's digits)
    check((pic[y0:y1, x0:x1] == R('0003')[y0:y1, x0:x1]).all(),
          'just hurt, fewer than three screens: the cockpit picture from the clean copy, his hit not in it')
    gu.hud_src = src(hurt)
    gu.ck_samples = [R('0012', a=damaged(1, base)), R('0012', a=damaged(2, base)), R('0012', a=damaged(3, base))]
    n = len(gu.s.sent)
    gu.clock_tile(105.2)
    got = tiles(gu, n)
    if got:
        (x, y, w, h), = got[0][0]
        check((np.frombuffer(got[0][1], np.uint8).reshape(h, w) == R('0012')[y:y + h, x:x + w]).all(),
              'host hurt: the clock live, his damage voted out')
    else:
        check(False, 'host hurt: the clock live, his damage voted out')
    whole[0] = True
    gu.hud_src = src(R('0012'))
    n = len(gu.s.sent)
    gu.clock_tile(105.5)
    check(len(gu.s.sent) == n, 'whole again, the clock as the last tile: nothing sent')
    WIN = W
    shot(gu, R('0012'))
    WIN = keep_win
    gu.hud_src = src(R('0012'))
    n = len(gu.s.sent)
    gu.clock_tile(106.0)
    check(len(tiles(gu, n)) == 1, 'after a whole cockpit picture: the clock tile again (the same time: over the picture)')
    # the picture squeezed in its thread (GCK_THREAD): the tile again only once it went, after it (both reliable, in
    # order): a tile sent before it showed the picture's older time up to a second
    cg.GCK_THREAD, keep_thread = True, cg.threading.Thread
    cg.threading.Thread = Later
    try:
        WIN = W
        gu.hud_src = lambda: (R('0012'), alpha.copy(), WIN, bytes(768))
        n = len(gu.s.sent)
        gu.cockpit()
        WIN = keep_win
        check(len(gu.s.sent) == n and th[0] is not None, 'the picture not sent yet (its thread)')
        gu.hud_src = src(R('0012'))
        gu.clock_tile(106.3)
        check(len(gu.s.sent) == n, 'before the picture went: no tile again')
        th[0]()
        gu.clock_tile(106.4)
        tags = [pk[:3] for pk in gu.s.sent[n:]]
        check(tags == [b'GCK', b'GPC'], 'the picture, then the tile right after it (%s)' % tags)
    finally:
        cg.GCK_THREAD, cg.threading.Thread = False, keep_thread
    gu.state = cg.SPECTATE
    gu.hud_src = src(R('0014'))
    n = len(gu.s.sent)
    gu.clock_tile(107.0)
    check(len(gu.s.sent) == n, 'watching the host: no clock tile (spec_panels sends his panels)')
    gu.state = cg.OK
    cg.CLOCK_TILE = False
    gu.clock_tile(108.0)
    check(len(gu.s.sent) == n, 'TN_COOP_CLOCK_TILE=0: none')
    cg.CLOCK_TILE = True

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
