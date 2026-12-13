# Offline check of the small box over the map in the recon's cockpit (no game, no port): the game takes its HUD regions
# from the helmet file of the suit worn (resource 763, the box its record 6), and the recon's (RESHLMHS) has the box at
# 147, 218 - 173, 244, 8 rows higher than the usual cockpit's 146, 226 - 172, 252 (13/12/2026: the host's weapon
# picture stayed in its top rows, the guest's was drawn over its frame). coop_guest.py box_rect finds it from the
# cockpit's COMM, map and WEAPON corners; CLEAR empties it there; coop_spec_view.py sends it from there.
# python live/test_coop_recon_box.py
import os, struct, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_recon_box')
import numpy as np
import coop_guest as cg
import coop_spec_view as sv
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = checks = 0


def check(ok, what):
    global fails, checks
    checks += 1
    fails += not ok
    print(('ok   ' if ok else 'FAIL ') + what)


# regions() as each helmet's resource 763 has them (records 9, 10, 11: COMM, map, WEAPON; 1: compass)
USUAL = [(17, 276, 99, 380), (118, 264, 202, 372), (217, 264, 299, 368), (33, 6, 289, 22)]
NORMAL = [(28, 272, 110, 376), (118, 260, 202, 368), (210, 272, 292, 376), (32, 5, 288, 22)]
RECON = [(30, 272, 112, 376), (118, 256, 202, 364), (209, 272, 291, 374), (32, 6, 288, 22)]
PIRATE = [(3, 258, 85, 364), (117, 284, 202, 394), (234, 258, 315, 364), (42, 116, 276, 132)]
OTHER = [(20, 270, 102, 374), (118, 262, 202, 370), (215, 266, 297, 370), (33, 6, 289, 22)]

check(cg.box_rect(USUAL) == (146, 226, 172, 252), 'the usual cockpit (RESHLMHH): 146, 226 - 172, 252')
check(cg.box_rect(NORMAL) == (147, 226, 173, 252), 'RESHLMHN: 147, 226 - 173, 252')
check(cg.box_rect(RECON) == (147, 218, 173, 244), 'the recon (RESHLMHS): 147, 218 - 173, 244, 8 rows higher')
check(cg.box_rect(PIRATE) == (147, 30, 172, 55), 'the pirate suit (RESHLMHP): 147, 30 - 172, 55, in its 3D window')
check(cg.box_rect(OTHER) == (146, 226, 172, 252), 'a cockpit not known: the usual box')
check(cg.box_rect([(x0, y0) for x0, y0, _, _ in RECON]) == (147, 218, 173, 244), 'corners alone (as RGN) are enough')

box = lambda reg: [q for q, _, _ in cg.Guest.clear_boxes(reg)][4]
check(box(USUAL) == (146, 226, 172, 252), "CLEAR's box in the usual cockpit: as before")
check(box(RECON) == (147, 218, 173, 244), "CLEAR's box in the recon's: its own (the host's picture emptied, the frame "
      "under it kept)")
check(box(PIRATE) == (147, 30, 172, 55), "CLEAR's box in the pirate's: its own, the usual place's art kept")
cb = [q for q, _, _ in cg.Guest.clear_boxes(RECON)]
check(cb[0] == (30, 273, 112, 376) and cb[2] == (118, 256, 202, 364), 'the panels still move as before')


class FakeGuest:
    def __init__(self, reg):
        self.reg, self.reads = reg, 0

    def regions(self):
        self.reads += 1
        return self.reg


fg = FakeGuest(RECON)
check(cg.Guest.box_now(fg) == (147, 218, 173, 244) and cg.Guest.box_now(fg) == (147, 218, 173, 244) and fg.reads == 1,
      'box_now: the recon box, its regions read once a second at most')


# coop_spec_view.py: the box sent where the host's cockpit has it
WIN = (1, 41, 318, 196)                                  # (the recon's 3D window: 1, 41 - 319, 237)
scr = np.full((400, 320), 7, np.uint8)
alpha = np.full((400, 320), 255, np.uint8)
alpha[41:237, 1:319] = 0
alpha[218:237, 147:173] = 255


def tiles(pk):
    n = struct.unpack_from('<H', pk, 12)[0]
    return [struct.unpack_from('<4h', pk, 14 + 8 * k) for k in range(n)], (zlib.decompress(pk[14 + 8 * n:]) if n else b'')


v = sv.SpecView()
hs, raw = tiles(v.packet((scr, alpha, WIN), 0, now=100.0, box=cg.box_rect(RECON))[0])
check(hs and hs[-1] == (147, 218, 26, 26), 'spectating the recon: the box sent from 147, 218: %s' % (hs[-1:],))
check((146, 226, 26, 26) not in hs, '... not from the usual place')
m = 26 * 26
check(raw[-m:] == b'\xff' * m, 'opaque (its rows in the 3D window drawn by the HUD)')
hs, _ = tiles(v.packet((scr, alpha, WIN), 0, now=100.2, box=cg.box_rect(USUAL))[0])
check((146, 226, 26, 26) in hs, 'another cockpit: the box afresh from its place')
pa = np.full((400, 320), 255, np.uint8)
pa[42:220, 34:285] = 0                                   # (the pirate's 3D window: 34, 42 - 285, 220)
hs, raw = tiles(sv.SpecView().packet((scr, pa, (34, 42, 251, 178)), 0, now=100.0, box=cg.box_rect(PIRATE))[0])
check(hs and hs[-1] == (147, 30, 25, 25), 'spectating the pirate: the box sent from 147, 30, in his 3D window: %s'
      % (hs[-1:],))

print('%d / %d checks passed' % (checks - fails, checks))
sys.exit(1 if fails else 0)
