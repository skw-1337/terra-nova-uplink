# The guest's beam from his gun. The game draws a beam weapon's shot (laser, ionic fusion rifle, multipulsar, pulsar,
# flare...) as a chain of 6/28 segments behind the bolt, over what it flew in each of its pictures. The player's shot
# leaves the gun at 0.04 forward, 0.12 to the side of the firing arm, 0.01 up from the eye (measured 18/11/2026 for the
# host and for the guest alike, coop_shot_log.py), and its first picture's chain starts at the gun: the thick line from
# the side of his view. The guest's shot is fired by the TN+ cave after the game moved its shots for that picture: the
# bolt is one step further when it is first drawn (laser: 1.9 forward instead of 1.2), and its first chain starts about
# 1 unit ahead, 0.12 aside: a short line near the middle of his view ("my laser is in the middle", the owner).
# For his window only, the missing piece is added to the beams of that moment: from the gun to the nearest end of his
# chain, on the same line, in its colour, entity GUN_ID + n (no entity of the game: his window draws it for one view as
# the game's own gun beam, viewer.gd _beam_flashes). Since 12/12/2026 the host's window gets the same packet and
# draws the piece too (live_bridge.py, guest.beams' return; its near-eye filter lifted for these entities).
import math, os, struct, time

ON = os.environ.get('TN_COOP_GUN_FLASH') != '0'   # TN_COOP_GUN_FLASH=0: off (his beams as the game has them)

GUN_ID = 0x10000
GUN_F = 0.04                       # the gun, forward of his eye (units)
NEAR = (0.12, 1.7)                 # his chain's nearest end, forward from his eye (units): its first picture
SIDE = (0.07, 0.17)                # ... aside (the arm's 0.12)
UP = 0.08
# ... more while his suit goes up or down fast (jets, a jump: 3-5 units a second): the bridge reads the game's beams an
# update or more after the cave fired, and his eye has moved on by then (12/12/2026: "he jumps and fires: the laser is
# broken", no piece added in the air). The margin grows by his vertical speed x UP_LAG, UP_MORE at most.
# TN_COOP_GUN_FLASH_AIR=0: UP only, as before.
UP_LAG, UP_MORE = 0.035, 0.2
AIR = os.environ.get('TN_COOP_GUN_FLASH_AIR') != '0'
# 13/12/2026 (still "he jumps and fires: the laser is broken, and the host does not see the same laser"): that vertical
# speed was taken between two calls of add, and the bridge calls it only while beams exist (and once a second): the
# first shot of a jump came with a speed of 0 (its last call 0.2 s to 1 s old), so with UP only, and the piece was not
# added to it in the air, on neither screen. And a margin is no match for where his eye was: the chain lies where his
# eye (and gun) were when the cave fired, his eye a game picture or more further on by now, up AND along his jump.
# Now his eye of each bridge turn is kept (note, coop_guest.py step) and the chain is looked for from his eye of now,
# then from those of the last HIST_S seconds (the newest first) with the plain margins; the piece's gun end is then
# where his gun was at that moment, on the chain's own line. None of them: his eye of now with up_for, as before.
# TN_COOP_GUN_FLASH_HIST=0: as before (his eye of now only).
HIST = os.environ.get('TN_COOP_GUN_FLASH_HIST') != '0'
HIST_S = 0.3                       # s: his eyes looked at, back from now (the bridge reads the beams 1 to 3 pictures late)
HIST_N = 40
HIST_STEP = 0.008                  # s: one kept at most this often (the game makes ~70 pictures a second; the bridge
                                   # turns faster than that: a finer history only costs time)
NEAR_EYE = 3.0                     # units: the beams looked at, an end this near his eye of now (his eye moves 1.5 at
                                   # most in HIST_S; the others are no piece of his gun, and cost nothing then)
_hist = []                         # [(time, eye, heading, pitch)], the newest first
# Review of 13/12/2026:
# - the piece's gun end was his gun at the eye the chain was found from (up to HIST_S old), and his own window pins it
#   at his gun in his camera of now (coop_motion.gd gun_beam): up to ~0.5 unit apart between the two screens while he
#   jumps. Now on both his gun at his eye of now (the game's state the beams were read in, which his window's view
#   and the host's window's suit of him show): 0.04 forward, 0.12 to the chain's side, 0.01 up, as coop_motion.gd
#   GUN_AT. TN_COOP_GUN_NOW=0: his gun at the eye it was found from, as before.
# - any beam of the game near his eyes was taken (some 37 of them, HIST_S back): a host's shot past his shoulder got a
#   piece from his gun. Now only a chain of his own shot: its line through one of his own bolts (class 5, shooter his
#   suit: own_bolts), ahead of its near end. TN_COOP_GUN_FLASH_OWN=0: any beam, as before.
# - his eyes of before a suit change (F6: the next squadmate) or a jump across the map are dropped (reset, JUMP).
GUN_NOW = os.environ.get('TN_COOP_GUN_NOW') != '0'
OWN = os.environ.get('TN_COOP_GUN_FLASH_OWN') != '0'
GUN_SIDE, GUN_UP = 0.12, 0.01      # his gun aside and up from his eye (coop_motion.gd GUN_AT)
OWN_TOL = 0.08                     # units: a chain's line this near one of his bolts is his
JUMP = 2.0                         # units: his eye this far from the last one kept: his old eyes dropped
PROJ_N = 0x1E                      # bytes a projectile record (the game's table: coop_shot_log.PROJ; +6 the shooter)


def reset():
    """his eyes and pieces forgotten (another suit: coop_guest.py take)"""
    _hist.clear()
    _last.clear()


def note(eye, heading, pitch, t=None):
    """his eye of this bridge turn (coop_guest.py step): eye x, y, z; heading, pitch in radians"""
    t = time.time() if t is None else t
    if _hist and (t < _hist[0][0] or math.dist(eye, _hist[0][1]) > JUMP):
        _hist.clear()              # (the clock went back: tests; or he is elsewhere: another suit, a jump across)
    elif _hist and t - _hist[0][0] < HIST_STEP:
        return
    _hist.insert(0, (t, tuple(eye), heading, pitch))
    del _hist[HIST_N:]


def vz_now(now=None):
    """his vertical speed (units a second) over his eyes of the last 0.1 s or so, 0 if none"""
    now = time.time() if now is None else now
    pts = [h for h in _hist if now - h[0] < 0.15]
    if len(pts) < 2 or pts[0][0] - pts[-1][0] < 0.01:
        return 0.0
    return (pts[0][1][2] - pts[-1][1][2]) / (pts[0][0] - pts[-1][0])
ONCE = 0.09                        # one picture of the game: a side's gun beam lasts this long (s), sent again with
                                   # each packet meanwhile, no new one on that side
_last = {}
LONG = 0.1                         # a chain's segment (laser, ionic rifle: 0.14-0.27); the pulsars' and the flare's
                                   # bars (0.02-0.06) start at his gun already: nothing added to them


def up_for(vz):
    """how far above or below his eye his chain's near end may be, his eye going up or down vz units a second"""
    return UP + (min(UP_MORE, abs(vz) * UP_LAG) if AIR else 0.0)


def _scan(ks, eye, heading, pitch, up):
    """his chain's near ends seen from one eye of his: (best, gun_there, f) as add uses them"""
    f = (math.cos(heading) * math.cos(pitch), math.sin(heading) * math.cos(pitch), math.sin(pitch))
    r = (math.sin(heading), -math.cos(heading), 0.0)
    u = (f[1] * r[2] - f[2] * r[1], f[2] * r[0] - f[0] * r[2], f[0] * r[1] - f[1] * r[0])
    rel = lambda p: (_dot([p[i] - eye[i] for i in range(3)], f), _dot([p[i] - eye[i] for i in range(3)], r),
                     _dot([p[i] - eye[i] for i in range(3)], u))
    best = {}                      # side (+1 / -1) -> (forward of the near end, near end, far end, colour)
    gun_there = set()
    for a, b, col in ks:
        ra, rb = rel(a), rel(b)
        near, far, rn = (a, b, ra) if ra[0] <= rb[0] else (b, a, rb)
        if abs(rn[2]) > up or not SIDE[0] <= abs(rn[1]) <= SIDE[1] or math.dist(a, b) < LONG:
            continue
        s = 1 if rn[1] > 0 else -1
        if rn[0] < NEAR[0]:
            gun_there.add(s)       # (a chain from his gun already: nothing to add)
        elif rn[0] <= NEAR[1] and (s not in best or rn[0] < best[s][0]):
            best[s] = (rn[0], near, far, col)
    return best, gun_there, f


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def own_bolts(tab, nent, proj, gid):
    """his own shots now: [(x, y, z)] of the class 5 entities whose projectile record (proj: the game's table, PROJ_N
    bytes a record) names his suit gid as the shooter. tab: the game's entity table (0x25 bytes an entity)"""
    out = []
    for i in range(1, nent):
        o = 0x25 * i
        if o + 0x1B > len(tab) or not tab[o] or tab[o + 1] != 5:
            continue
        rec = struct.unpack_from('<h', tab, o + 3)[0]
        if 0 <= rec and PROJ_N * rec + 8 <= len(proj) and struct.unpack_from('<h', proj, PROJ_N * rec + 6)[0] == gid:
            out.append(tuple(v / 65536 for v in struct.unpack_from('<3i', tab, o + 0x0F)))
    return out


def _his(a, b, bolts):
    """the chain a-b is his shot's: its line passes within OWN_TOL of one of his bolts, ahead of the chain's end
    nearer that bolt's way back (the bolt flies on from it)"""
    d = [b[i] - a[i] for i in range(3)]
    ln = math.sqrt(_dot(d, d))
    if ln < 1e-6:
        return False
    d = [v / ln for v in d]
    for p in bolts:
        q = [p[i] - a[i] for i in range(3)]
        t = _dot(q, d)
        off = math.sqrt(max(_dot(q, q) - t * t, 0.0))
        if off < OWN_TOL and (t > ln - OWN_TOL or t < OWN_TOL):   # (beyond either end, along the line)
            return True
    return False


def add(pk, eye, heading, pitch, up=UP, now=None, bolts=None):
    """the 'BEAM' packet with his gun's segments added (eye: x, y, z; heading, pitch in radians, + up; up: up_for;
    bolts: own_bolts, his shots now: only their chains get a piece; None: any chain, as before)"""
    if len(pk) < 6:
        return pk
    n = struct.unpack_from('<H', pk, 4)[0]
    if len(pk) != 6 + 29 * n:
        return pk
    now = time.time() if now is None else now
    ks = []                        # the beams with an end near his eye (NEAR_EYE), not a piece of ours already
    for k in range(n):
        ent, x0, y0, z0, x1, y1, z1, col = struct.unpack_from('<i6fB', pk, 6 + 29 * k)
        a, b = (x0, y0, z0), (x1, y1, z1)
        if ent < GUN_ID and min(math.dist(a, eye), math.dist(b, eye)) < NEAR_EYE and \
                (not OWN or bolts is None or _his(a, b, bolts)):
            ks.append((a, b, col))
    tries = [(eye, heading, pitch, UP)] if ks else []
    if HIST and ks:
        tries += [(h[1], h[2], h[3], UP) for h in _hist if 0.0 <= now - h[0] < HIST_S]
    if ks:
        tries.append((eye, heading, pitch, up))
    best, gun_there, f = {}, set(), None
    f_now = (math.cos(heading) * math.cos(pitch), math.sin(heading) * math.cos(pitch), math.sin(pitch))
    r_now = (math.sin(heading), -math.cos(heading), 0.0)
    u_now = (r_now[1] * f_now[2] - r_now[2] * f_now[1], r_now[2] * f_now[0] - r_now[0] * f_now[2],
             r_now[0] * f_now[1] - r_now[1] * f_now[0])   # (up: r is the game's (sin h, -cos h) side, his left)
    for e_, h_, p_, up_ in tries:
        best, gun_there, f = _scan(ks, e_, h_, p_, up_)
        if best or gun_there:
            break
    dot = _dot
    add_ = []
    for s in list(_last):                  # (sent with every packet while it lasts: online his view goes with the
        if now - _last[s][0] < ONCE:       # beams of its moment only; his window draws it once)
            add_.append(_last[s][1])
            best.pop(s, None)
        else:
            del _last[s]
    for s, (fw, near, far, col) in best.items():
        if s in gun_there:
            continue
        d = [near[i] - far[i] for i in range(3)]
        ln = math.sqrt(dot(d, d))
        if ln < 1e-4:
            continue
        d = [v / ln for v in d]
        back = -dot(d, f)          # how fast the line comes back towards his eye
        if back < 0.5:
            continue
        if GUN_NOW:                # (his gun of now: the same point on both screens, coop_motion.gd GUN_AT)
            gun = [eye[i] + f_now[i] * GUN_F + r_now[i] * s * GUN_SIDE + u_now[i] * GUN_UP for i in range(3)]
        else:
            gun = [near[i] + d[i] * (fw - GUN_F) / back for i in range(3)]
        add_.append(struct.pack('<i6fB', GUN_ID + (1 if s > 0 else 2), *gun, *near, col))
        _last[s] = (now, add_[-1])
    if not add_:
        return pk
    return b'BEAM' + struct.pack('<H', n + len(add_)) + pk[6:] + b''.join(add_)
