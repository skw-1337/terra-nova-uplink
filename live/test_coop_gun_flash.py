# Offline check of coop_gun_flash.py (no game, no port): the guest's gun piece is added to his laser's chain when the
# chain's near end is level with his eye; one 0.13 below it (his eye gone up since the cave fired: jets, a jump) gets
# it only with the margin of his vertical speed (up_for), never past UP + UP_MORE; TN_COOP_GUN_FLASH_AIR=0: UP only.
# His eyes of the last turns (note, TN_COOP_GUN_FLASH_HIST): the first shot of a jump (no vertical speed known from
# the calls of add) and a jump aside get the piece from his eye of the moment the cave fired, its gun end at his gun
# of then; his vertical speed from those eyes (vz_now); TN_COOP_GUN_FLASH_HIST=0: as before.
# python live/test_coop_gun_flash.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_gun_flash')
import coop_gun_flash as gf
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

EYE = (100.0, 100.0, 10.0)
fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


def chain(dz, dy=0.0):
    """a laser chain from 1.0 forward, 0.12 to his right, dz below his eye (heading 0: +x), dy more aside"""
    a = (EYE[0] + 1.0, EYE[1] - 0.12 - dy, EYE[2] - dz)
    b = (EYE[0] + 1.25, EYE[1] - 0.12 - dy, EYE[2] - dz)
    return b'BEAM' + struct.pack('<H', 1) + struct.pack('<i6fB', 5, *a, *b, 0x44)


def added(dz, up=gf.UP):
    gf._last.clear()
    gf._hist.clear()
    p = chain(dz)
    return len(gf.add(p, EYE, 0.0, 0.0, up)) > len(p)


def piece(out, n_in=1):
    """the gun piece added to packet out (entity, gun end, near end), else None"""
    n = struct.unpack_from('<H', out, 4)[0]
    if n <= n_in:
        return None
    r = struct.unpack_from('<i6fB', out, 6 + 29 * n_in)
    return r[0], r[1:4], r[4:7]


check(added(0.0), 'level with his eye: the piece added')
check(not added(0.13), 'standing, 0.13 below: none (as before)')
check(added(0.13, gf.up_for(4.0)), 'going up 4 units a second: added')
check(not added(0.30, gf.up_for(30.0)), 'never more than UP + UP_MORE')
gf.AIR = False
check(gf.up_for(4.0) == gf.UP, 'TN_COOP_GUN_FLASH_AIR=0: UP only')
gf.AIR = True

# his eyes of the last turns: he jumps (4 units/s up), the cave fired at T, the beams read 60 ms later
T = 1000.0
fire_eye = EYE
now_eye = (EYE[0], EYE[1], EYE[2] + 0.25)


def jumped(now_eye, hist=True, vz=0.0, chain_pk=None):
    gf._last.clear()
    gf._hist.clear()
    gf.HIST = hist
    for k in range(8):                    # one turn every 10 ms from T - 0.01 on, his eye going up 4 units/s...
        t = T - 0.01 + 0.01 * k
        z = fire_eye[2] + 4.0 * (t - T)
        gf.note((fire_eye[0], fire_eye[1], z) if now_eye[1] == fire_eye[1] else
                (fire_eye[0], fire_eye[1] + (now_eye[1] - fire_eye[1]) * (t - T) / 0.06, fire_eye[2]), 0.0, 0.0, t)
    p = chain_pk or chain(0.0)            # (the chain where his eye was at T: level with it)
    out = gf.add(p, now_eye, 0.0, 0.0, gf.up_for(vz), now=T + 0.065)
    gf.HIST = True
    return piece(out)


pc = jumped(now_eye)
check(pc is not None, 'first shot of a jump (no speed from add), his eye 0.25 above the chain: the piece added from his eye of then')
if pc:
    want = (fire_eye[0] + gf.GUN_F, fire_eye[1] - 0.12, fire_eye[2])
    err = max(abs(a - b) for a, b in zip(pc[1], want))
    check(err < 0.01, 'its gun end at his gun of then (0.04 forward, 0.12 aside, level): off by %.4f' % err)
    check(pc[0] == gf.GUN_ID + 1, 'on the side of the chain (GUN_ID + 1: the game\'s (sin h, -cos h) side)')
    check(max(abs(a - b) for a, b in zip(pc[2], (EYE[0] + 1.0, EYE[1] - 0.12, EYE[2]))) < 1e-4,
          'its far end on the chain\'s near end')
check(jumped(now_eye, hist=False) is None, 'TN_COOP_GUN_FLASH_HIST=0: none (as before, speed 0 from add)')
side_eye = (EYE[0], EYE[1] + 0.25, EYE[2])
check(jumped(side_eye) is not None, 'a jump aside (his eye 0.25 to the side since): the piece added from his eye of then')
check(jumped(side_eye, hist=False) is None, '... none without his eyes of then')
check(jumped(now_eye, chain_pk=chain(0.5)) is None, 'a chain 0.5 below all his eyes: none (not his gun\'s)')
gf._hist.clear()
for k in range(10):
    gf.note((0.0, 0.0, 4.0 * 0.01 * k), 0.0, 0.0, 50.0 + 0.01 * k)
vz = gf.vz_now(50.09)
check(abs(vz - 4.0) < 0.01, 'his vertical speed from his eyes of the last turns: %.3f (4)' % vz)
check(gf.vz_now(51.0) == 0.0, 'none of them recent: 0')
gf.note((0.0, 0.0, 0.0), 0.0, 0.0, 10.0)
check(len(gf._hist) == 1, 'the clock gone back: his old eyes dropped')
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
