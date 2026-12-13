# Offline check of coop_guest.py face_on_screen (no game, no port): the guest's face as coop_name.py wrote it in the
# game's portrait is found where the host's screen shows it (a COMM panel's pilot place), not when another picture
# is there, not without a face.
# python live/test_coop_host_face.py
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_host_face')
import numpy as np
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Tag:
    face_px = None


rng = np.random.default_rng(3)
face = rng.integers(1, 256, (27, 21), dtype=np.uint8)
scr = rng.integers(0, 256, (400, 320), dtype=np.uint8)
gu = cg.Guest.__new__(cg.Guest)
gu.tag = Tag()
gu.hud_src = lambda: (scr, None)


def found():
    gu.gfac_scan_t = 0.0                                    # (each call a full look: not twice a second)
    at = gu.face_on_screen()
    gu.gfac_at = at or (-1, -1)                             # (as host_marker keeps it)
    return at


check(found() is None, 'no face written: none')
gu.tag.face_px = face.tobytes()
check(found() is None, 'not on the screen: none')
scr[277 + 28:277 + 28 + 27, 18:39] = face                   # (the COMM panel's second pilot)
check(found() == (18, 305), 'found at %s' % (gu.gfac_at,))
scr[300, 25] ^= 0xFF                                        # (a pixel of the HUD over it)
check(found() == (18, 305), 'one pixel off: still found')
scr[277 + 28:277 + 28 + 27, 18:39] = 0
check(found() is None, 'the panel shows something else: none')
gu.gfac_at, gu.gfac_scan_t = (-1, -1), time.time()
check(gu.face_on_screen() is None, 'just looked: not again before half a second')
# a face whose rows are plain, on a cockpit with large plain stretches: few candidates looked at, quickly
plain = face.copy()
plain[0] = plain[13] = plain[26] = 5
scr[240:400, 0:140] = 5
scr[300:327, 60:81] = plain
gu.tag.face_px = plain.tobytes()
t0 = time.perf_counter()
at = found()
ms = (time.perf_counter() - t0) * 1000
check(at == (60, 300) and ms < 20, 'plain rows on a plain cockpit: found at %s in %.1f ms' % (at, ms))
gu.tag.face_px = np.full((27, 21), 5, np.uint8).tobytes()
check(found() is None, 'a face of one colour: none (it would be found anywhere)')
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
