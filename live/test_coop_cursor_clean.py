# Offline check of coop_cursor_clean.py (no game, no port): the host's game cursor (a red cross, as the game's over
# the cockpit) drawn on a dashboard of a few flat colours with an edge, half over the 3D window's frame, then taken
# out: every pixel back as it was on the flat parts, alpha and the frame's still mask too, nothing else touched, the
# given arrays left as they were; no cursor (None): the same arrays.
# python live/test_coop_cursor_clean.py
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_cursor_clean')
import numpy as np
import coop_cursor_clean as cc
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


H, W = 400, 320
win = (11, 42, 298, 199)                                   # the 3D window (fx0, fy0, fw, fh)
scr = np.full((H, W), 7, np.uint8)                         # the cockpit
alpha = np.full((H, W), 255, np.uint8)
fx0, fy0, fw, fh = win
scr[fy0:fy0 + fh, fx0:fx0 + fw] = 40                       # the 3D (left out by the guest's cockpit)
alpha[fy0:fy0 + fh, fx0:fx0 + fw] = 0
scr[205:241, 100:220] = 23                                 # the dashboard rising in the window: the frame's
alpha[205:241, 100:220] = 255
scr[205, 100:220] = 24                                     # its top edge, another colour
still = np.zeros((fh, fw), bool)
still[205 - fy0:241 - fy0, 100 - fx0:220 - fx0] = True
clean = (scr.copy(), alpha.copy(), still.copy())

# the cross: 11 x 11, arms 1 pixel wide, red (index 0x8F), a dark middle (index 1); 0 = transparent
cur = np.zeros((11, 11), np.uint8)
cur[5, :] = 0x8F
cur[:, 5] = 0x8F
cur[5, 5] = 1
m = cur != 0


def drawn(x0, y0):
    s, a = clean[0].copy(), clean[1].copy()
    z = s[y0:y0 + 11, x0:x0 + 11]
    z[m] = cur[m]
    za = a[y0:y0 + 11, x0:x0 + 11]
    za[m] = 255
    st = clean[2].copy()
    st[y0 - fy0:y0 - fy0 + 11, x0 - fx0:x0 - fx0 + 11] |= m   # (still and opaque there: the frame's, for the bridge)
    return s, a, st


# 1. over the dashboard, its top arm across the top edge and into the 3D above it (as in the owner's video)
x0, y0 = 177, 200
s, a, st = drawn(x0, y0)
keep = (s.copy(), a.copy(), st.copy())
o_s, o_a, o_st = cc.erase(s, a, st, win, (x0, y0, m))
check((s == keep[0]).all() and (a == keep[1]).all() and (st == keep[2]).all(), 'the arrays given: untouched')
check(not (o_s == 0x8F).any(), 'no red pixel of the cross left')
flat = np.ones((H, W), bool)                                # (away from colour edges: exactly as before)
flat[204:207] = False
check((o_s[flat] == clean[0][flat]).all(), 'screen: every pixel off the edge row as without the cursor (%d differ)'
      % int((o_s[flat] != clean[0][flat]).sum()))
check((o_a == clean[1]).all(), 'alpha: as without the cursor (%d differ)' % int((o_a != clean[1]).sum()))
check((o_st == clean[2]).all(), 'still mask: as without the cursor (%d differ)' % int((o_st != clean[2]).sum()))
check((o_s == clean[0]).all(), 'screen: the edge row under its arm too, its own colour (%d differ)'
      % int((o_s != clean[0]).sum()))
out = np.ones((H, W), bool)
out[y0:y0 + 11, x0:x0 + 11] = False
check((o_s[out] == s[out]).all() and (o_a[out] == a[out]).all(), 'nothing outside the cursor box changed')

# 2. no cursor found: the same arrays back
r = cc.erase(s, a, st, win, None)
check(r[0] is s and r[1] is a and r[2] is st, 'no cursor: the arrays as given')

# 3. at the screen's edge (not wholly on it): left as it is; no still mask: screen and alpha done
r = cc.erase(s, a, st, win, (315, 0, m))
check(r[0] is s, 'a cursor not wholly on the screen: left')
o2 = cc.erase(s, a, None, win, (x0, y0, m))
check(o2[2] is None and not (o2[0] == 0x8F).any(), 'no still mask: the cursor taken out all the same')

# 4. switched off
cc.ON = False
check(cc.erase(s, a, st, win, (x0, y0, m))[0] is s, 'TN_COOP_CURSOR_CLEAN=0: not done')
cc.ON = True

print('FAILED: %d' % fails if fails else 'all ok')
sys.exit(1 if fails else 0)
