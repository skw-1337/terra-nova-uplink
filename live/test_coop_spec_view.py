# Offline check of coop_spec_view.py (no game, no port): the host's dot flag (8) comes with a fresh packet as soon as
# the host's crosshair changes, never on his map; the small weapon box under the 3D window is sent whole and opaque
# (146, 226 to 172, 252) when it changes, and only it when nothing else did.
# python live/test_coop_spec_view.py
import os, struct, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_spec_view')
import numpy as np
import coop_spec_view as sv
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

WIN = (11, 42, 298, 199)
fails = checks = 0


def check(ok, what):
    global fails, checks
    checks += 1
    fails += not ok
    print(('ok   ' if ok else 'FAIL ') + what)


def src():
    scr = np.full((400, 320), 7, np.uint8)
    alpha = np.full((400, 320), 255, np.uint8)         # (the cockpit around: opaque)
    alpha[42:241, 11:309] = 0                          # (the 3D: see-through)
    alpha[100:110, 150:170] = 255                      # (a mark over it)
    alpha[226:241, 146:172] = 255                      # (the weapon box's top rows, drawn over the 3D)
    return scr, alpha


def tiles(pk):
    flags, n = pk[11], struct.unpack_from('<H', pk, 12)[0]
    hs = [struct.unpack_from('<4h', pk, 14 + 8 * k) for k in range(n)]
    raw = zlib.decompress(pk[14 + 8 * n:]) if n else b''
    return flags, hs, raw


scr, alpha = src()
v = sv.SpecView()
t = 100.0
pks = v.packet((scr, alpha, WIN), 0, now=t)
f, hs, raw = tiles(pks[0])
check(f & sv.F_FRESH and not f & sv.F_DOT, 'first packet: fresh, no dot')
check(hs and hs[-1] == (146, 226, 26, 26), 'the box sent whole: %s' % (hs[-1:],))
m = 26 * 26
check(raw[-m:] == b'\xff' * m and raw[-2 * m:-m] == bytes([7]) * m, 'the box opaque, its own pixels')

t += 0.2
check(v.packet((scr, alpha, WIN), 0, now=t) == [], 'nothing changed: nothing sent')

t += 0.2
scr2 = scr.copy()
scr2[245, 150] = 99                                    # (a box pixel below the 3D window lights)
pks = v.packet((scr2, alpha, WIN), 0, now=t)
f, hs, raw = tiles(pks[0]) if pks else (0, [], b'')
check(hs == [(146, 226, 26, 26)] and not f & sv.F_FRESH, 'the box changed: only it, not afresh (%s)' % hs)
check(raw[(245 - 226) * 26 + 4] == 99, 'its lit pixel in the packet')

t += 0.2
pks = v.packet((scr2, alpha, WIN), 0, now=t, cross=1)
f, hs, raw = tiles(pks[0]) if pks else (0, [], b'')
check(pks and f & sv.F_FRESH and f & sv.F_DOT, 'the host takes the dot: fresh at once, flag 8')

t += 0.2
pks = v.packet((scr2, alpha, WIN), 1, now=t, cross=1)
f, hs, raw = tiles(pks[0]) if pks else (0, [], b'')
check(pks and not f & sv.F_DOT and f & sv.F_MAP, 'on his map: no dot')
check(all(h[:2] != (146, 226) or h[1] < 241 for h in hs) and (146, 226, 26, 26) not in hs, 'on his map: no box')

t += 0.2
pks = v.packet((scr2, alpha, WIN), 0, now=t, cross=2)
f, hs, raw = tiles(pks[0]) if pks else (0, [], b'')
check(pks and not f & sv.F_DOT, 'no crosshair at all (none): no dot')

t += 0.2
a3 = alpha.copy()
a3[230, 150] = 0                                       # (a see-through pixel of the box inside the 3D window)
pks = v.packet((scr2, a3, WIN), 0, now=t)
f, hs, raw = tiles(pks[0]) if pks else (0, [], b'')
bi = [k for k, h in enumerate(hs) if h == (146, 226, 26, 26)]
off = sum(2 * h[2] * h[3] for h in hs[:bi[0]]) if bi else 0
check(bi and raw[off + 26 * 26 + 4 * 26 + 4] == 0 and raw[off + 4 * 26 + 4] == 0 and raw[off + 26 * 26 + 20 * 26 + 4] == 255,
      'in the 3D window the box keeps the see-through pixels (never the game\'s 3D), below it opaque')

sv.SPEC_BOX = False
v2 = sv.SpecView()
pks = v2.packet((scr, alpha, WIN), 0, now=200.0)
f, hs, raw = tiles(pks[0])
check((146, 226, 26, 26) not in hs, 'TN_COOP_SPEC_BOX=0: no box')

print('%d / %d checks passed' % (checks - fails, checks))
sys.exit(1 if fails else 0)
