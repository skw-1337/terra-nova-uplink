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


def damaged(seed):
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
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
