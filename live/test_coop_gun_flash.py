# Offline check of coop_gun_flash.py (no game, no port): the guest's gun piece is added to his laser's chain when the
# chain's near end is level with his eye; one 0.13 below it (his eye gone up since the cave fired: jets, a jump) gets
# it only with the margin of his vertical speed (up_for), never past UP + UP_MORE; TN_COOP_GUN_FLASH_AIR=0: UP only.
# His eyes of the last turns (note, TN_COOP_GUN_FLASH_HIST): the first shot of a jump (no vertical speed known from
# the calls of add) and a jump aside get the piece from his eye of the moment the cave fired, its gun end at his gun
# of then; his vertical speed from those eyes (vz_now); TN_COOP_GUN_FLASH_HIST=0: as before.
# Review of 13/12/2026: the gun end at his gun of NOW on both screens (coop_motion.gd GUN_AT, read from that file:
# where his own window pins it), not where it was when the cave fired (TN_COOP_GUN_NOW=0: as before); his eyes of the
# last turns all different (heading too), the chain found from the one it was fired from; a host's shot past his
# shoulder gets no piece, only a chain through one of his own bolts does (own_bolts from the game's tables;
# TN_COOP_GUN_FLASH_OWN=0: any); his eyes dropped with another suit (reset) or a jump across (JUMP).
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
    want = (now_eye[0] + gf.GUN_F, now_eye[1] - 0.12, now_eye[2] + 0.01)
    err = max(abs(a - b) for a, b in zip(pc[1], want))
    check(err < 1e-4, 'its gun end at his gun of now (0.04 forward, 0.12 aside, 0.01 up), as his window pins it: off by %.4f' % err)
    check(pc[0] == gf.GUN_ID + 1, 'on the side of the chain (GUN_ID + 1: the game\'s (sin h, -cos h) side)')
    check(max(abs(a - b) for a, b in zip(pc[2], (EYE[0] + 1.0, EYE[1] - 0.12, EYE[2]))) < 1e-4,
          'its far end on the chain\'s near end')
gf.GUN_NOW = False
pc_old = jumped(now_eye)
gf.GUN_NOW = True
check(pc_old is not None and max(abs(a - b) for a, b in zip(pc_old[1], (fire_eye[0] + gf.GUN_F, fire_eye[1] - 0.12, fire_eye[2]))) < 0.01,
      'TN_COOP_GUN_NOW=0: at his gun of then, as before')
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

# --- review of 13/12/2026 ---------------------------------------------------------------------------------------------
import math, re
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'coop_motion.gd'), encoding='utf-8').read()
m = re.search(r'const GUN_AT := Vector3\(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)', src)
gun_at = tuple(float(v) for v in m.groups()) if m else None


def his_frame(p, eye, h, pt):
    """p in his camera's frame as coop_motion.gd's (x: his right, y: up, z: back)"""
    f = (math.cos(h) * math.cos(pt), math.sin(h) * math.cos(pt), math.sin(pt))
    right = (-math.sin(h), math.cos(h), 0.0)
    up = (right[1] * f[2] - right[2] * f[1], right[2] * f[0] - right[0] * f[2], right[0] * f[1] - right[1] * f[0])
    up = tuple(-v for v in up)
    d = [p[i] - eye[i] for i in range(3)]
    dot = lambda a, b: sum(x * y for x, y in zip(a, b))
    return (dot(d, right), dot(d, up), -dot(d, f))


def chain_h(eye, h, pt, side, fwd=1.0, ln=0.25):
    """a chain from his gun's side of eye (side +1: the game's (sin h, -cos h) side), fwd ahead"""
    f = (math.cos(h) * math.cos(pt), math.sin(h) * math.cos(pt), math.sin(pt))
    r = (math.sin(h), -math.cos(h), 0.0)
    a = tuple(eye[i] + f[i] * fwd + r[i] * 0.12 * side for i in range(3))
    b = tuple(eye[i] + f[i] * (fwd + ln) + r[i] * 0.12 * side for i in range(3))
    return a, b


# 1. the same gun end on both screens: the packet's (the host's window) in his frame is GUN_AT (his own window's pin)
check(gun_at is not None, 'coop_motion.gd: GUN_AT read %s' % (gun_at,))
worst = 0.0
for h in (0.0, 0.8, 2.4, -1.9):
    for pt in (0.0, 0.35, -0.5):
        for side in (1, -1):
            gf._last.clear(); gf._hist.clear()
            T2 = 2000.0
            fire = (100.0, 100.0, 10.0)
            for k in range(10):                    # he jumps: up 4 units/s, turning 1 radian/s, 10 ms a turn
                t = T2 - 0.06 + 0.01 * k
                gf.note((fire[0], fire[1], fire[2] + 4.0 * (t - T2)), h + (t - T2), pt, t)
            a, b = chain_h(fire, h, pt, side)       # (fired at T2 from his eye of then)
            pk = b'BEAM' + struct.pack('<H', 1) + struct.pack('<i6fB', 7, *a, *b, 0x44)
            eye_now = (fire[0], fire[1], fire[2] + 4.0 * 0.03)
            pc = piece(gf.add(pk, eye_now, h + 0.03, pt, gf.up_for(4.0), now=T2 + 0.03))
            if pc is None or gun_at is None:
                worst = 9.0
                continue
            want = (gun_at[0] * (-1.0 if pc[0] == gf.GUN_ID + 1 else 1.0), gun_at[1], gun_at[2])
            got = his_frame(pc[1], eye_now, h + 0.03, pt)
            worst = max(worst, max(abs(x - y) for x, y in zip(got, want)))
check(worst < 1e-4, 'his gun end in his frame is GUN_AT, where his window pins it, headings and pitches all round (off %.5f)' % worst)

# 2. his eyes of the last turns all different (he turns and moves): the chain is found from the one it was fired from
gf._last.clear(); gf._hist.clear()
eyes = []
for k in range(25):
    t = 3000.0 + 0.01 * k
    e = (50.0 + 0.05 * k, 60.0 + 0.03 * k, 5.0 + 0.04 * k)
    eyes.append((t, e, 0.3 + 0.04 * k))
    gf.note(e, 0.3 + 0.04 * k, 0.1, t)
t_f, e_f, h_f = eyes[9]                             # fired at the tenth turn
a, b = chain_h(e_f, h_f, 0.1, 1)
pk = b'BEAM' + struct.pack('<H', 1) + struct.pack('<i6fB', 7, *a, *b, 0x44)
eye_now, h_now = eyes[-1][1], eyes[-1][2]
pc = piece(gf.add(pk, eye_now, h_now, 0.1, gf.UP, now=eyes[-1][0] + 0.005))
check(pc is not None and max(abs(x - y) for x, y in zip(pc[2], a)) < 1e-4,
      'his eyes all different: the chain found from the eye it was fired from, its far end on the chain')

# 3. only his own shot's chain: a host's shot past his shoulder (a chain on his gun's side, the host's bolt beyond it)
gf._last.clear(); gf._hist.clear()
a, b = chain_h(EYE, 0.0, 0.0, 1)
host_pk = b'BEAM' + struct.pack('<H', 1) + struct.pack('<i6fB', 9, *a, *b, 0x44)
his_bolt = [(b[0] + 0.9, b[1], b[2])]               # (his bolt flies on along the chain's line)
host_bolt_elsewhere = [(EYE[0] + 5.0, EYE[1] + 3.0, EYE[2])]
check(piece(gf.add(host_pk, EYE, 0.0, 0.0, gf.UP, bolts=[])) is None, 'none of his bolts in the air: no piece on a host\'s shot past him')
gf._last.clear()
check(piece(gf.add(host_pk, EYE, 0.0, 0.0, gf.UP, bolts=host_bolt_elsewhere)) is None, 'his bolt elsewhere: no piece on that chain')
gf._last.clear()
check(piece(gf.add(host_pk, EYE, 0.0, 0.0, gf.UP, bolts=his_bolt)) is not None, 'his bolt on its line, ahead: the piece added')
gf._last.clear()
gf.OWN = False
check(piece(gf.add(host_pk, EYE, 0.0, 0.0, gf.UP, bolts=[])) is not None, 'TN_COOP_GUN_FLASH_OWN=0: any chain, as before')
gf.OWN = True
gf._last.clear()
# own_bolts from the game's tables: entity 3 a shot of his (gid 12), entity 4 the host's (gid 1)
tab = bytearray(0x25 * 6)
proj = bytearray(gf.PROJ_N * 10)
for ent, rec, who, x in ((3, 2, 12, 101.0), (4, 5, 1, 140.0)):
    o = 0x25 * ent
    tab[o], tab[o + 1] = 1, 5
    struct.pack_into('<h', tab, o + 3, rec)
    struct.pack_into('<3i', tab, o + 0x0F, int(x * 65536), int(100 * 65536), int(10 * 65536))
    struct.pack_into('<h', proj, gf.PROJ_N * rec + 6, who)
ob = gf.own_bolts(bytes(tab), 6, bytes(proj), 12)
check(len(ob) == 1 and abs(ob[0][0] - 101.0) < 1e-6, 'own_bolts: his shot only, not the host\'s (%s)' % (ob,))

# 4. another suit (F6) or a jump across: his old eyes dropped
gf._hist.clear()
gf.note((0.0, 0.0, 0.0), 0.0, 0.0, 70.0)
gf.note((0.1, 0.0, 0.0), 0.0, 0.0, 70.01)
gf.note((40.0, 0.0, 0.0), 0.0, 0.0, 70.02)
check(len(gf._hist) == 1, 'his eye 40 units on in one turn: the eyes before dropped')
gf.note((40.1, 0.0, 0.0), 0.0, 0.0, 70.03)
gf.reset()
check(not gf._hist and not gf._last, 'reset (another suit): his eyes and pieces forgotten')
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)
