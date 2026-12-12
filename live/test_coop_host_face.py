# Offline check of coop_guest.py face_on_screen (no game, no port): the guest's face as coop_name.py wrote it in the
# game's portrait is found where the host's screen shows it (a COMM panel's pilot place), not when another picture
# is there, not without a face.
# python live/test_coop_host_face.py
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import coop_guest as cg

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
check(gu.face_on_screen() is None, 'no face written: none')
gu.tag.face_px = face.tobytes()
check(gu.face_on_screen() is None, 'not on the screen: none')
scr[277 + 28:277 + 28 + 27, 18:39] = face                   # (the COMM panel's second pilot)
check(gu.face_on_screen() == (18, 305), 'found at %s' % (gu.face_on_screen(),))
scr[300, 25] ^= 0xFF                                        # (a pixel of the HUD over it)
check(gu.face_on_screen() == (18, 305), 'one pixel off: still found')
scr[277 + 28:277 + 28 + 27, 18:39] = 0
check(gu.face_on_screen() is None, 'the panel shows something else: none')
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
